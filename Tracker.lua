-- The tracker window: the gold per hour of a farming session that the player starts, pauses and resets.
-- Keeps and draws the session of this character and listens to the loot messages. GoldSession.lua reads them, counts
-- the gold and writes a line for each income, Sessions.lua counts the time, and the parts that look as in the other
-- windows come from SessionWindow.lua and Frames.lua. The bar is that of RarityBar.lua, the list at one of its pieces
-- that of RarityList.lua.
-- Reset saves the session to the history, and so does another dungeon, where a new one begins, at once or, if the
-- session is paused, with a click. Also decides when looted items get a second price from TSM.lua, and shows the second
-- value that comes of it in a line below the number and a row below Total. The button in front of Total opens the list
-- of the loot, whose window is in LootWindow.lua. After a Reset that saved, the rows keep the amounts of that session
-- in gray until the next Start.
-- The tracker can also show a saved session from the history, with the parts of SavedSession.lua. Its field view.entry
-- says so, and nothing else. The present session goes on meanwhile, and whatever draws something of it asks
-- showsPresent first.
-- In this order: the amounts, then the second value and the lines, then the sums of the items and rarities, then the
-- drawing, then the window with the list. So an error in a line costs what stands behind it, and never an amount.

local _, ns = ...
local sizes = ns.sizes

-- Sizes in UI units. Only what the other windows do not have; the rest is in ns.sizes.
local GAP_ABOVE_ITEMS_NOTE = 3 -- from the lower edge of the name
local GAP_IN_SECOND_LINE_TEXT = 6 -- between the word and its sum

local USUAL_GOLD = 88888 -- there is always room for this. A wider amount makes the window wider.

-- The button for the list of loot. Its art is that of the game's red buttons, whose ends are too wide here, so only the
-- drawn corners of them are left: of each piece from left to right the width, and where it begins and ends in the
-- picture. On it lies a picture of our own, because the game has none of a list: three lines, each with a dot in front.
local LIST_SIZE, LIST_CLICK_OVERHANG = 20, 2
local ART = "Interface\\Buttons\\UI-Panel-Button-"
local PIECES = {
  { width = 6, from = 0, to = 0.046875 }, { width = 8, from = 0.265625, to = 0.359375 },
  { width = 6, from = 0.578125, to = 0.625 },
}
local ART_RIGHT, ART_BOTTOM = 0.625, 0.6875 -- where the button ends in it
local LIST_LINES = { 5, 9, 13 } -- how far each is below the upper edge
local LIST_PARTS = { { left = 4, width = 2 }, { left = 8, width = 8 } } -- of each line: the dot and the line itself
local LIST_LINE_HEIGHT = 2
local LIST_MOVES = 1 -- how far the picture goes to the right and down while the button is pressed in

local TITLE = "Gold per Hour"
ns.LOOT_TITLE = "Session Loot" -- of the list of loot
local COINS = "Coins"
local INCOMPLETE = "Some loot could not be counted."
local ONLY_COINS = "Not counted in this language"
-- In the place of the number, as ns.drawWords takes them
local IN_FIRST_MINUTE = { words = ns.FIRST_MINUTE_WORDS }
local WITHOUT_SESSION = { words = ns.NO_SESSION, line = "Start one to count your gold." }

local reader = ns.createReader(_G) -- the client keeps its texts there under their names

-- Returns the line for the second value below the number, with its parts in the fields name and sum. It goes into the
-- field secondLine of its window. There ns.layOutTop places it for a window with a session, as long as the field
-- hasSecondLine gives it room.
function ns.createSecondLine(window)
  local line = CreateFrame("Frame", nil, window.content)
  line:SetFrameLevel(line:GetFrameLevel() + 1) -- above the strip that shows while the player points at it
  line.name = line:CreateFontString(nil, "ARTWORK", "GoldStacksFontNormal")
  line.name:SetPoint("LEFT", line, "LEFT", 0, 0)
  line.name:SetText(ns.AUCTION)
  line.sum = line:CreateFontString(nil, "ARTWORK", "GoldStacksFontNumber")
  return line
end

-- Writes the sum into that line and makes it as wide as word and sum are drawn, so that both together stand in its
-- middle.
function ns.fillSecondLine(line, text)
  local height = ns.scale(sizes.ROW_TEXT)
  if line.textHeight ~= height then -- once for each Text Size, because this runs with every loot
    line.textHeight, line.nameWidth = height, ns.measureWidest(line.name, { ns.AUCTION })
  end
  line:SetWidth(line.nameWidth + ns.scale(GAP_IN_SECOND_LINE_TEXT) + ns.measureSums(line.sum, height, { text }))
  line.sum:SetText(text)
  ns.hangSum(line.sum, height, "RIGHT", line, "RIGHT", 0, 0)
end

local tracker = ns.createSessionWindow("GoldStacksTracker", TITLE)
tracker.barRests = true -- without a session there is nothing that the bar could show
local number, note = tracker.number, tracker.note
local mainButton, resetButton = tracker.mainButton, tracker.resetButton
local secondLine = ns.createSecondLine(tracker)
tracker.secondLine = secondLine
local function hangOnTracker(frame) return ns.hangTooltip(frame, tracker) end -- for the tooltips below

-- One of the two parts of Total: its row, and the light for when the amount grows.
local function createPart(name, icon)
  local row = ns.createRow(tracker, name)
  row.icon:SetTexture(icon)
  return { row = row, flash = ns.createFade(ns.createStripFrame(row), sizes.STRIP_ALPHA) }
end

local coins = createPart(COINS, "Interface\\Icons\\inv_misc_coin_01")
ns.colorBorder(coins.row, NORMAL_FONT_COLOR) -- as its piece of the bar
local items = createPart(ITEMS, "Interface\\Icons\\Inv_misc_bag_08")
items.row.border:Hide() -- they have no one color: each rarity has its own in the bar
local bar = ns.createRarityBar(tracker)
local rarityList -- at a piece of it, see below

local itemsNote = items.row:CreateFontString(nil, "ARTWORK", "GoldStacksFontHighlightSmall")
itemsNote:SetPoint("TOPLEFT", items.row.name, "BOTTOMLEFT", 0, -GAP_ABOVE_ITEMS_NOTE)

local totalRow = ns.createRow(tracker, TOTAL)
totalRow.border:Hide()
local secondRow = ns.createRow(tracker, ns.AUCTION)
secondRow.border:Hide()
ns.explainAuction(secondRow, hangOnTracker, ns.AUCTION_OF_LOOT)
-- The same for the line, over the whole width, so that it does not change with the sum. Only the large form has it: in
-- the small one the window itself has a tooltip, and would lose the mouse to it.
local lineArea = CreateFrame("Frame", nil, tracker.body)
lineArea:SetPoint("CENTER", secondLine, "CENTER", 0, 0)
ns.explainAuction(lineArea, hangOnTracker, ns.AUCTION_OF_LOOT)

local historyButton = ns.createSwitch(tracker, HISTORY)
historyButton:SetPoint("BOTTOMRIGHT", tracker.content, "BOTTOMRIGHT", 0, 0)
local view = ns.createSavedView(tracker, TITLE, historyButton)

-- In the empty place of the icon in front of Total
local listButton = CreateFrame("Button", nil, totalRow)
listButton:SetSize(LIST_SIZE, LIST_SIZE)
listButton:SetPoint("CENTER", totalRow.icon, "CENTER", 0, 0)
listButton:SetHitRectInsets(-LIST_CLICK_OVERHANG, -LIST_CLICK_OVERHANG, -LIST_CLICK_OVERHANG, -LIST_CLICK_OVERHANG)
do -- so that the names in here are not in the way of the rest of the file
  local pieces, left = {}, 0
  for index, part in ipairs(PIECES) do
    local piece = listButton:CreateTexture(nil, "BACKGROUND")
    piece:SetTexCoord(part.from, part.to, 0, ART_BOTTOM)
    piece:SetSize(part.width, LIST_SIZE)
    piece:SetPoint("TOPLEFT", listButton, "TOPLEFT", left, 0)
    pieces[index] = piece
    left = left + part.width
  end
  local goldFrame = listButton:CreateTexture(nil, "OVERLAY")
  goldFrame:SetTexture("Interface\\Buttons\\CheckButtonHilight")
  goldFrame:SetBlendMode("ADD")
  goldFrame:SetAllPoints(listButton)
  -- The client shows this layer only while the player points at the button.
  local light = listButton:CreateTexture(nil, "HIGHLIGHT")
  light:SetTexture(ART .. "Highlight")
  light:SetTexCoord(0, ART_RIGHT, 0, ART_BOTTOM)
  light:SetBlendMode("ADD")
  light:SetAllPoints(listButton)

  local picture = CreateFrame("Frame", nil, listButton) -- of its own, so that it moves as one and lies above the light
  picture:SetSize(LIST_SIZE, LIST_SIZE)
  local marks = {}
  for _, top in ipairs(LIST_LINES) do
    for _, part in ipairs(LIST_PARTS) do
      local mark = picture:CreateTexture(nil, "ARTWORK")
      mark:SetSize(part.width, LIST_LINE_HEIGHT)
      mark:SetPoint("TOPLEFT", picture, "TOPLEFT", part.left, -top)
      table.insert(marks, mark)
    end
  end

  local isOpen, isPointed = false, false
  -- isHeld: true while the mouse is pressed on it, left out otherwise.
  local function draw(isHeld)
    local isPressedIn = isOpen or isHeld
    for _, piece in ipairs(pieces) do
      piece:SetTexture(ART .. (isPressedIn and "Down" or "Up"))
    end
    goldFrame:SetShown(isOpen) -- pressed in alone is hard to see at this size
    local moved = isPressedIn and LIST_MOVES or 0
    picture:SetPoint("TOPLEFT", listButton, "TOPLEFT", moved, -moved)
    local color = isPointed and HIGHLIGHT_FONT_COLOR or NORMAL_FONT_COLOR
    for _, mark in ipairs(marks) do
      mark:SetColorTexture(color.r, color.g, color.b)
    end
  end
  local function point(isNowPointed)
    isPointed = isNowPointed
    draw()
  end
  draw()

  -- isListOpen: whether the window shows the loot of what the rows show, or that there is no session
  function ns.setLootButton(isListOpen)
    isOpen = isListOpen
    draw()
    if GameTooltip:IsOwned(listButton) then
      listButton.UpdateTooltip() -- at once, because it says what the next click does
    end
  end

  listButton:SetScript("OnEnter", function() point(true) end)
  listButton:SetScript("OnLeave", function() point(false) end)
  listButton:SetScript("OnHide", function() point(false) end)
  listButton:SetScript("OnMouseDown", function(_, mouseButton) draw(mouseButton == "LeftButton") end)
  listButton:SetScript("OnMouseUp", function() draw() end)
  listButton:SetScript("OnClick", function()
    rarityList.close()
    ns.toggleLoot(tracker, ns.getShownEntry()) -- from LootWindow.lua, which loads later
  end)
  ns.addTooltip(listButton, hangOnTracker, function()
    GameTooltip_SetTitle(GameTooltip, ns.LOOT_TITLE)
    GameTooltip_AddNormalLine(GameTooltip, "The loot counted in this session, and when you got it.")
    GameTooltip_AddInstructionLine(GameTooltip, isOpen and "<Click to hide>" or "<Click to show>")
  end)
end

local dimmedWhileLoading = {
  number, items.row.gold, items.row.silver, items.row.copper, totalRow.gold, totalRow.silver, totalRow.copper,
  secondLine.sum, secondRow.gold, secondRow.silver, secondRow.copper,
}

-- Nil without a session. A saved one is put here only after ns.reopenSession, because until then its time is
-- measured with the clock of the last login.
local session
-- How many lines were written since the login, of all sessions together. Never goes back, so the list of loot can tell
-- which of them it does not show yet.
local lineCount = 0

-- Whether there is room for line and row of the second value. Only measureAndDraw changes it. The row is always there
-- then, the line only below a number.
local showsSecond = false
local measureInPlace -- from ns.connectWindow, for when they come or go

-- For the list of loot, which only reads it. Nil without a session. Then lineCount.
function ns.getGoldSession()
  return session, lineCount
end

-- Returns the entry that Reset has just saved, whose amounts stand in the rows until the next Start. Nil in a session,
-- after a login, and if that session was not saved or the player has deleted it.
function ns.getEndedEntry()
  local ended = tracker.ended
  return not session and ended and ended.entry or nil
end

-- Returns the entry of the history whose amounts the rows show, nil for those of the session, or none at all. The list
-- of loot goes by it.
function ns.getShownEntry()
  return view.entry or ns.getEndedEntry()
end

-- Whether the tracker shows this entry after a click in the history.
function ns.isSavedShown(entry)
  return view.entry == entry
end

-- Whether something of the present session may be drawn. Otherwise it is only counted, and the next opening or the way
-- back from a saved session draws it.
local function showsPresent()
  return tracker:IsVisible() and not view.entry
end

-- Returns coins, items, Total and the second value of the present, nil for each that is "--": of the session, or of the
-- one that Reset has just saved. Nothing without either.
local function getPresentAmounts()
  local entry = ns.getEndedEntry()
  if not session and not entry then return end
  local from = session or tracker.ended
  -- By the entry, because that has none if it was saved without one. History and list go by it too.
  local second = ns.getSecondSum(session or entry)
  if reader.onlyCoins then return from.coins, nil, from.coins, (session or second) and from.coins end
  return from.coins, from.items, from.coins + from.items, second
end

-- The same for what the rows show, also for a saved session. There nil stands for what nobody knows.
local function getAmounts()
  local entry = view.entry
  if not entry then return getPresentAmounts() end
  local loot = view.loot or {}
  local hasItems = not reader.onlyCoins or loot.items ~= 0
  return loot.coins, hasItems and loot.items or nil, entry.copper, ns.getSecondSum(entry)
end

-- Returns the second value per hour, nil for "--".
local function getSecondPerHour(now)
  local sum = session and ns.getSecondSum(session)
  return sum and ns.getRate(sum, ns.getSeconds(session, now))
end

-- Measuring

local goldRoom -- how wide the gold column is

-- Returns how wide the gold column has to be for the usual amount, for what the rows show now, and for the present,
-- also while they show a saved session: the way there and back must not make the window narrower. Total has at least as
-- many digits as Coins and Items.
local function measureGold()
  local texts = { ns.goldText(USUAL_GOLD * COPPER_PER_GOLD) }
  for _, getSums in ipairs({ getAmounts, getPresentAmounts }) do
    local _, _, total, second = getSums()
    table.insert(texts, ns.goldText(total or 0))
    table.insert(texts, ns.goldText(showsSecond and second or 0))
  end
  return ns.measureSums(totalRow.gold, ns.scale(sizes.ROW_TEXT), texts)
end

-- Measures every text the window can show, whether shown or not, so that no state changes its size. Only a session of
-- 100 hours or more and an amount above the usual one make it wider, and only the second value makes it higher.
local function layOut()
  rarityList.close() -- it hangs on what moves here
  local names = { COINS, ITEMS, TOTAL }
  local notes = {
    ns.START_SAVES, ns.LAST_SAVED, ns.NOTHING_TO_SAVE, ns.FIRST_MINUTE, INCOMPLETE, ns.GROUP_SHARE,
  }
  local plainRows = { totalRow }
  if showsSecond then
    table.insert(names, ns.AUCTION)
    table.insert(notes, ns.SECOND_MISSED)
    table.insert(plainRows, secondRow)
  end
  tracker.hasSecondLine = showsSecond
  secondRow:SetShown(showsSecond)

  ns.fitTexts(tracker)
  ns.fitButton(mainButton)
  ns.fitButton(resetButton)
  ns.fitButton(historyButton)

  local widths = ns.measureColumns(coins.row)
  widths.name = ns.measureWidest(coins.row.name, names)
  goldRoom = measureGold()
  widths.gold = goldRoom
  widths.content = math.max(
    widths.content,
    ns.getRowWidth(coins.row, widths),
    mainButton:GetWidth() + sizes.GAP_BETWEEN_BUTTONS + resetButton:GetWidth()
      + sizes.GAP_BEFORE_HISTORY + historyButton:GetWidth(),
    view.measure(),
    ns.measureWidest(note, notes),
    sizes.ICON_SIZE + sizes.GAP_BEFORE_NAME
      + ns.measureWidest(itemsNote, { SELL_PRICE, RETRIEVING_ITEM_INFO, ONLY_COINS })
  )

  local top = ns.layOutTop(tracker, widths, session, GetTime())
  lineArea:SetSize(widths.content + 2 * sizes.ROW_OVERHANG, ns.getSecondLineHeight(tracker))
  local rowHeight = ns.getRowHeight(sizes.MIN_ROW_HEIGHT)
  ns.placeRow(coins.row, widths, top, rowHeight)
  top = top + rowHeight
  ns.placeRow(items.row, widths, top, rowHeight)
  -- The line under Items begins within the row, because it hangs from the name in the middle of it.
  top = top + (rowHeight + items.row.name:GetStringHeight()) / 2 + GAP_ABOVE_ITEMS_NOTE + ns.getNoteHeight()
  ns.layOutBottom(tracker, plainRows, widths, top)
end

-- Drawing

-- The note about what became of the last session, if this one has begun in another dungeon. In no saved table, so it is
-- gone after a reload.
local lastNote

local shownTens, showsLoading -- what the last drawing went by: the tens of the counted seconds, the loading note
-- And what isElsewhere has said, and whether a click on "Start" saves the paused session first then
local wasElsewhere, savesFirst = false, false

-- Returns every note about the session that applies now. The large form has room for the first one only, and nothing
-- else writes a note about a session there.
local function getNotes(now)
  local notes = {}
  if savesFirst then
    table.insert(notes, ns.START_SAVES)
  elseif lastNote and ns.getSeconds(session, now) < ns.LAST_SAVED_SECONDS then
    table.insert(notes, lastNote)
  end
  if session.isIncomplete then
    table.insert(notes, INCOMPLETE)
  end
  if not ns.getPerHour(session, now) then
    table.insert(notes, ns.FIRST_MINUTE)
  end
  if showsSecond and session.secondMissed then
    table.insert(notes, ns.SECOND_MISSED)
  end
  if session.hasShare then
    table.insert(notes, ns.GROUP_SHARE)
  end
  return notes
end

local function formatRate(entry)
  return GetMoneyString(ns.getRate(entry.copper, entry.seconds), true)
end

-- Returns the words that stand in the place of the number while there is none, as ns.drawWords takes them. Asked anew
-- at each drawing, because colorblind mode changes the signs of an amount.
local function getWords()
  return session and IN_FIRST_MINUTE or ns.getEndWords(tracker, formatRate) or WITHOUT_SESSION
end

-- Returns what is missing in the items, nil for nothing.
local function getItemsNote(isLoading)
  return reader.onlyCoins and ONLY_COINS or isLoading and RETRIEVING_ITEM_INFO or nil
end

-- Returns what bar and list show: the session, or what is known of a saved one. Nil without either, and if nobody knows
-- what the saved one is made of.
local function getLoot()
  if view.entry then return view.loot end
  if session and reader.onlyCoins then -- a session from another language of the game can have items all the same
    return { coins = session.coins, items = 0, hasShare = session.hasShare }
  end
  return session
end

-- isStill: true if nothing may glide. Without a session there is nothing in the bar.
local function drawBar(isStill)
  local loot = getLoot()
  local isPaused = not view.entry and session ~= nil and not session.runningSince
  bar.draw(loot and ns.getPieces(loot) or {}, isPaused, isStill)
end

rarityList = ns.createRarityList(tracker, bar, function()
  local _, _, _, second = getAmounts()
  return ns.readLoot(getLoot()), showsSecond and (not view.entry or second ~= nil)
end)

-- Writes the line under Items. text: what is missing in the items, nil for nothing. isResting: whether the row is gray
local function drawItemsNote(text, isResting)
  itemsNote:SetText(text or SELL_PRICE)
  local color = (text or not isResting) and HIGHLIGHT_FONT_COLOR or GRAY_FONT_COLOR
  itemsNote:SetTextColor(color.r, color.g, color.b)
end

-- Writes the sum into the line below the number. text: nil for no line
-- Call it only once in a drawing, with what holds at its end, or strip and tooltip of the line would blink.
local function drawSecondLine(text)
  secondLine:SetShown(text ~= nil)
  lineArea:SetShown(text ~= nil)
  if text then
    ns.fillSecondLine(secondLine, text)
  end
end

-- Draws all that follows from the amounts at once, so that Total never lags behind. Goes by showsLoading.
-- The bar glides to new amounts. Whoever wants it to stand still draws it once more afterwards.
local function drawAmounts(now)
  if not tracker.isBeingDragged then -- as in ns.drawClock
    if ns.hasSecondValue() ~= showsSecond then
      measureInPlace() -- also draws everything, and so comes here once more
      ns.drawLoot(true)
      return
    end
    if measureGold() > goldRoom then
      layOut()
    end
  end
  local perHour = session and ns.getPerHour(session, now)
  ns.drawNumber(tracker, perHour and GetMoneyString(perHour, true), getWords())
  local coinsAmount, itemsAmount, total, second = getAmounts()
  if total then -- without any amount the rows are empty, see draw
    ns.setAmount(coins.row, coinsAmount)
    ns.setAmount(items.row, itemsAmount)
    ns.setAmount(totalRow, total)
  end
  if session then -- what rests has an alpha of its own, see ns.restRow
    for _, text in ipairs(dimmedWhileLoading) do
      text:SetAlpha(showsLoading and sizes.LOADING_ALPHA or 1)
    end
  end

  drawBar()

  drawItemsNote(getItemsNote(showsLoading), not session)
  note:SetText(session and getNotes(now)[1] or "")

  local secondPerHour = showsSecond and perHour and getSecondPerHour(now)
  drawSecondLine(showsSecond and perHour and (secondPerHour and GetMoneyString(secondPerHour, true) or ns.NO_VALUE)
    or nil)
  if showsSecond and total then
    ns.setAmount(secondRow, second)
  end
end

-- Runs every second. While a saved session is shown, the clock is hidden, and only its text goes to the lower left.
local function drawTime()
  local now = GetTime()
  local tens, isLoading = ns.drawClock(tracker, session, now, layOut), next(session.waiting) ~= nil
  if view.entry then
    view.drawPresent(session, tracker.clock:GetText())
  elseif tens ~= shownTens or isLoading ~= showsLoading then
    shownTens, showsLoading = tens, isLoading
    drawAmounts(now)
  end
end

-- Returns whether the session is paused and ends where the character is now. Then a click on its button begins a new
-- one there. For a paused session also returns the place, as ns.getZone does.
local function isElsewhere(now)
  if not session or session.runningSince then return false end
  local name, kind = ns.getZone()
  return ns.isSplitAt(session, now, name, kind), name, kind
end

-- Draws what the present session does while the tracker shows a saved one, and nothing else of it.
local function drawMeanwhile()
  ns.drawSession(tracker, session, drawTime) -- its clock goes on
  tracker.light:Hide()
  if session then
    drawTime()
  else
    view.drawPresent()
  end
end

-- Writes the amount into a row, or makes it gray and empty without one.
local function drawSavedRow(row, copper)
  ns.restRow(row, copper == nil)
  if copper then
    ns.setAmount(row, copper)
  else
    ns.clearRow(row)
  end
end

local function drawSaved()
  drawMeanwhile()
  local entry, loot = view.entry, view.loot
  tracker.barBox:SetShown(loot ~= nil)
  drawBar(true)

  local coinsAmount, itemsAmount, total, second = getAmounts()
  drawSavedRow(coins.row, coinsAmount)
  drawSavedRow(items.row, itemsAmount)
  drawSavedRow(totalRow, total)
  if showsSecond then
    drawSavedRow(secondRow, second)
  end
  drawItemsNote(loot and not itemsAmount and ONLY_COINS or nil, not itemsAmount)
  secondLine.sum:SetAlpha(1) -- an item of the present session may be loading
  drawSecondLine(showsSecond and second and GetMoneyString(ns.getRate(second, entry.seconds), true) or nil)
  view.draw(formatRate(entry))
end

-- Sets everything, so that nothing is left over from the state before, no motion either, and no open list at the bar.
-- Only while the window is visible.
local function draw()
  rarityList.close()
  coins.flash:Stop()
  items.flash:Stop()
  view.swap()
  if view.entry then
    drawSaved()
    return
  end

  local now = GetTime()
  wasElsewhere = isElsewhere(now)
  savesFirst = wasElsewhere and not ns.whyNotSaved(session, now)
  ns.drawSession(tracker, session, drawTime, wasElsewhere, savesFirst and ns.START_SAVES or nil)

  for _, row in ipairs({ coins.row, items.row, totalRow, secondRow }) do
    ns.restRow(row, not session)
    if not session and not ns.getEndedEntry() then
      ns.clearRow(row)
    end
  end

  shownTens, showsLoading = nil, false
  if session then
    drawTime()
  else
    drawAmounts()
  end

  drawBar(true)
end

-- The second value: what the same loot brings by the prices of the addon TradeSkillMaster, TSM for short

local hasWorked = false -- whether TSM had prices once since the login or the last click on the switch

-- GoldStacksCharacterDB.trackerTSM: true while the player has switched the second value on, anything else for off
function ns.isTrackerTSMOn()
  return GoldStacksCharacterDB.trackerTSM == true
end

-- Whether a looted item gets a second price at this moment
local function canAskTSM()
  if not ns.isTrackerTSMOn() or ns.getTSMState() ~= "works" then return false end
  hasWorked = true
  return true
end

-- Whether there is a second value to show. A yes stays, also when TSM fails later. A no is asked anew each time.
function ns.hasSecondValue()
  return hasWorked or canAskTSM()
end

-- The only place that writes the choice. Off is the default, so nothing is saved for it. Whether TSM is there does not
-- matter. An open tracker and an open list of loot follow at once, a closed one when it opens.
function ns.switchTrackerTSM(isOn)
  if isOn then
    GoldStacksCharacterDB.trackerTSM = true
  else
    GoldStacksCharacterDB.trackerTSM = nil
  end
  hasWorked = false
  if tracker:IsVisible() then
    measureInPlace()
  end
  ns.drawLoot()
end

-- Both for ns.countWaiting

-- Returns the price of one item in copper, nil while it is still loading, 0 when there is none, its quality, and how
-- it binds, as Enum.ItemBind has it.
local function getVendorPrice(link)
  local _, _, quality, _, _, _, _, _, _, _, price, _, _, bindType = C_Item.GetItemInfo(link)
  return price, quality, bindType
end

-- Called once all vendor amounts are counted. So not even the question whether TSM is there comes before them.
-- Returns copper for one looted item, nil if it has no second price, and whether these prices are off.
-- quality, bindType: what getVendorPrice returns. Gray items get none, and neither do those that are bound as soon as
-- they are picked up, quest items, and those of which the game does not tell how they bind.
local function getSecondPrice(link, quality, bindType)
  if not canAskTSM() then return nil, true end
  local bind = Enum.ItemBind
  local canBeSold = bindType == bind.None or bindType == bind.OnEquip or bindType == bind.OnUse
  if canBeSold and quality and quality > Enum.ItemQuality.Poor then
    return ns.getTSMPrice(link)
  end
end

-- Counting the loot. It goes on while the window is closed, and the next opening draws it.

local eventFrame = CreateFrame("Frame")

-- Listens to loot and to changes of the zone only while a session runs, and to item prices only while an item waits for
-- one. While loot is counted only this is needed, because no session starts or stops there.
local function chooseEvents()
  local isRunning = session ~= nil and session.runningSince ~= nil
  ns.listen(eventFrame, {
    CHAT_MSG_MONEY = isRunning,
    CHAT_MSG_LOOT = isRunning and not reader.onlyCoins,
    ZONE_CHANGED_NEW_AREA = isRunning,
    PLAYER_LEAVING_WORLD = isRunning,
    GET_ITEM_INFO_RECEIVED = session ~= nil and next(session.waiting) ~= nil,
  })
end

-- Has to follow every start and stop of the session. The pause sign on the button at the minimap goes with it, because
-- behind a closed window nothing is drawn.
local function listen()
  chooseEvents()
  ns.drawMinimapButton()
end

-- Draws what has changed with looted items. hasGrown, changed: from ns.countWaiting
local function drawItems(hasGrown, changed)
  -- The loading note can go here. Only drawTime lets it come, so that a short wait does not flicker.
  local isLoading = showsLoading and next(session.waiting) ~= nil
  -- An item that no vendor buys changes only its line, and with it the second value.
  if hasGrown or changed or isLoading ~= showsLoading then
    showsLoading = isLoading
    drawAmounts(GetTime())
  end
  if hasGrown then
    items.flash:Restart()
  end
end

-- Counts every waiting item that has a price by now.
local function countWaiting()
  chooseEvents() -- before the prices are asked for, because one may arrive inside the call
  local hasGrown, changed = ns.countWaiting(session, getVendorPrice, getSecondPrice)
  chooseEvents()
  if showsPresent() then
    drawItems(hasGrown, changed)
  end
  ns.followLoot(changed)
end

-- Whether an item with this number waits for its price. Looks at the waiting list itself, so that those of a saved
-- session count too. A link without a number may be any item.
local function isWaitingFor(itemID)
  for link in pairs(session.waiting) do
    local waitingID = tonumber(link:match("|Hitem:(%d+)"))
    if not waitingID or waitingID == itemID then return true end
  end
  return false
end

local countQueued = false

-- Joins all prices that arrive in one frame into one count on the next. Never counts at once, because a price may
-- arrive while countWaiting is asking for it.
local function queueCount()
  if countQueued then return end
  countQueued = true
  C_Timer.After(0, function()
    countQueued = false
    if session then -- the player may have pressed Reset in the meantime
      countWaiting()
    end
  end)
end

local function countCoins(copper, isShare)
  ns.addCoins(session, copper, isShare, GetServerTime())
  lineCount = lineCount + 1
  if showsPresent() then
    drawAmounts(GetTime())
    coins.flash:Restart()
  end
  ns.followLoot()
end

local function markIncomplete()
  session.isIncomplete = true
  if showsPresent() then
    note:SetText(getNotes(GetTime())[1])
  end
end

-- Items are read only from CHAT_MSG_LOOT and coins only from CHAT_MSG_MONEY: in Russian both have the same text.
local function onLootMessage(event, text)
  -- Before anything else touches the text: a hidden one must not even be compared.
  if issecretvalue(text) then
    markIncomplete()
  elseif event == "CHAT_MSG_LOOT" then
    local link, count = reader.readItem(text)
    if link then
      ns.addItem(session, link, count, GetServerTime())
      lineCount = lineCount + 1
      countWaiting()
    end
  else
    local copper, isUnclear, isShare = reader.readCoins(text)
    if copper then
      countCoins(copper, isShare)
    elseif isUnclear then
      markIncomplete()
    end
  end
end

-- The end of a session

-- The only place that ends a session, for Reset and for another dungeon: saves it if there is something to save, and
-- puts the new one in its place. Until the entry is in the history, nothing has happened to the session, so an error
-- up to there does not lose it. After that nothing is left that can fail.
-- new: made before, nil for Reset
-- Returns the entry, or nil and the reason from ns.toEntry if nothing was saved. The third value is the session that
-- has ended.
local function finish(now, new)
  -- A price that arrived in this frame would otherwise be counted only on the next one.
  ns.countWaiting(session, getVendorPrice, getSecondPrice)
  local entry, reason = ns.toEntry(session, now, GetServerTime(), UnitName("player"), reader.onlyCoins,
    ns.hasSecondValue())
  if entry then
    ns.addEntry(GoldStacksDB.history, entry)
  end
  local finished = session
  session, GoldStacksCharacterDB.session = new, new
  return entry, reason, finished
end

-- What an entry gets once it is saved. Comes after the drawing, so that an error in the lines or in another window
-- cannot disturb the tracker. entry: may be nil. finished: its session
local function completeEntry(entry, finished)
  ns.awaitItems(tracker) -- a rarity that comes from now on is too late, see askRarities
  if not entry then return end
  ns.moveLines(entry, finished)
  ns.limitLists(GoldStacksDB.history, entry)
  ns.showSaved(entry)
end

-- Another dungeon: ends the session as Reset does and begins a new one there. name, kind: from ns.getZone
-- isClick: true if the player has clicked "Start" in a paused session, left out at the door
local function split(now, name, kind, isClick)
  local entry, _, finished = finish(now, ns.startSession(now, GetServerTime(), name, kind))
  -- No other reason: with less than a minute no place ends a session.
  lastNote = entry and ns.LAST_SAVED or ns.NOTHING_TO_SAVE
  if isClick then
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
  end
  listen()
  if entry then
    ns.tellSplit(name, isClick)
  end
  if showsPresent() then
    draw()
  elseif tracker:IsVisible() then -- the saved session stays, with its bar and with a list that is open there
    drawMeanwhile()
  end
  completeEntry(entry, finished)
  ns.drawLoot(not isClick)
end

-- For every moment in which the character may be somewhere else. It may come several times for one door, and also while
-- the game still tells the old place. While a session runs, that only makes the new one begin later: the old place is
-- its last dungeon, or none at all. A paused session stays as it is, but what its button does goes by the place, for
-- some seconds maybe by an old one. That matters only for a click within these seconds, so nothing waits for it. It is
-- drawn only if that has changed, because a drawing closes the list at the bar.
local function followZone()
  if not session then return end
  if not session.runningSince then
    if showsPresent() and isElsewhere(GetTime()) ~= wasElsewhere then
      draw()
    end
    return
  end
  local now = GetTime()
  local name, kind = ns.getZone()
  if ns.isSplitAt(session, now, name, kind) then
    split(now, name, kind)
  else
    ns.enterZone(session, now, name, kind)
  end
end

-- The buttons

-- What Start, Pause and Resume do, and the button of the small form. In a paused session it goes by where the character
-- is now, and not by the word on the button.
local function startOrPause()
  local now = GetTime()
  if not session then
    session = ns.startSession(now, GetServerTime(), ns.getZone())
    GoldStacksCharacterDB.session = session
    ns.forgetEnd(tracker)
    lastNote = nil
  elseif session.runningSince then
    ns.pauseSession(session, now)
  else
    local startsNew, name, kind = isElsewhere(now)
    if startsNew then
      split(now, name, kind, true)
      return
    end
    ns.resumeSession(session, now)
    ns.enterZone(session, now, name, kind) -- during a pause nothing was listened to
  end
  PlaySound(session.runningSince and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON
    or SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
  listen()
  draw()
  ns.drawLoot()
end
mainButton:SetScript("OnClick", startOrPause)
tracker.playButton:SetScript("OnClick", startOrPause)

-- Both buttons for Reset, that of the large form and that of the small one
local function reset()
  local entry, reason, finished = finish(GetTime())
  -- Numbers and not the session itself, so that nothing can change them any more.
  ns.keepEnd(tracker, entry and { entry = entry, coins = finished.coins, items = finished.items }
    or { why = ns.WHY_NOT_SAVED[reason] })
  PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
  listen()
  draw()
  ns.playWords(tracker)
  completeEntry(entry, finished)
  ns.followReset(entry)
end
resetButton:SetScript("OnClick", reset)
tracker.smallResetButton:SetScript("OnClick", reset)

historyButton:SetScript("OnClick", function()
  rarityList.close()
  ns.toggleHistory(tracker) -- from History.lua, which loads after this file
end)

function ns.setHistoryButton(isOpen)
  ns.setSwitch(historyButton, isOpen)
end

-- The tooltip of the small form

local function addMoney(name, copper, isTitle)
  ns.addAmount(name, copper and GetMoneyString(copper, true) or ns.NO_VALUE, isTitle)
end

-- Without a session and without the amounts of a saved one the words in the window say everything. Only what the player
-- has to know before Start is missing there, which the large form has below Items.
local function hasDetails()
  return session ~= nil or ns.getEndedEntry() ~= nil or reader.onlyCoins
end

local function writeDetails()
  local coinsAmount, itemsAmount, total, second = getAmounts()
  if not session then
    GameTooltip_SetTitle(GameTooltip, getWords().words)
  end
  if not total then
    GameTooltip_AddHighlightLine(GameTooltip, ONLY_COINS)
    return
  end

  addMoney(TOTAL, total, session ~= nil)
  if showsSecond then
    addMoney(ns.AUCTION, second)
  end
  addMoney(COINS, coinsAmount)
  addMoney(ITEMS, itemsAmount)
  local notes = session and getNotes(GetTime()) or {}
  notes[#notes + 1] = getItemsNote(showsLoading) -- may be nil
  ns.addNotes(notes)
  if showsSecond then
    GameTooltip_AddBlankLineToTooltip(GameTooltip)
    ns.addAuctionNote()
  end
end

-- Opening, closing and changed settings

local leftWithArrow -- the saved session that the tracker has shown until a click on its arrow, until the others know

local function measureAndDraw()
  if tracker:IsVisible() then
    if view.entry and tracker.state.isSmall then -- a saved one is only shown large, so this was the arrow
      leftWithArrow = view.leave()
    end
    showsSecond = ns.hasSecondValue()
    layOut()
    draw()
  end
end

local toggleWindow
toggleWindow, measureInPlace = ns.connectWindow(tracker, measureAndDraw, writeDetails, hasDetails)
tracker:HookScript("OnDragStart", rarityList.close) -- not before, because the window has just got its own handler
CVarCallbackRegistry:RegisterCallback("colorblindMode", measureAndDraw, tracker)

-- A saved session in the tracker: every way in and out. First what the tracker shows changes, then its window, and only
-- then the list of loot and the history hear of it, so that an error in one of them leaves a tracker that is right.

-- After the way back from this entry. A list of loot that shows it goes along, and its row is not lit any more.
local function tellLeft(entry)
  if ns.isLootOpen(entry) then -- this and the next two are from files that load later
    ns.leadLoot(ns.getShownEntry())
  end
  ns.markShown()
end

local function goBack()
  local entry = view.leave()
  measureInPlace()
  PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_OFF)
  tellLeft(entry)
end
view.backButton:SetScript("OnClick", goBack)

-- After the arrow has changed its picture
tracker.sizeButton.MinimizeButton:HookScript("OnClick", function()
  local entry = leftWithArrow
  leftWithArrow = nil
  if entry then
    tellLeft(entry)
  end
end)

-- For the X, the command and the minimap. Whatever closes the window also leads back, so it opens with the present.
function ns.toggleTracker()
  local entry = view.leave()
  toggleWindow()
  if entry then
    tellLeft(entry)
  end
end
tracker.closeButton:SetScript("OnClick", ns.toggleTracker)

-- For a click on a session in the history: shows it, or leads back if it is there already.
function ns.toggleSaved(entry)
  if view.entry == entry then
    goBack()
    return
  end
  if tracker:IsShown() then
    PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
  else
    toggleWindow() -- makes the same sound
  end
  view.show(entry)
  measureInPlace() -- a small window grows
  tracker:Raise()
  ns.leadLoot(entry)
  ns.markShown()
end

-- After the player has deleted this entry from the history: its amounts go at once, and if the tracker shows it, that
-- goes back to the present. The list of loot goes along to the session, and without one it closes. Each on its own, so
-- that an error in one of them does not keep the other one there. The first error goes on to the caller.
function ns.dropSaved(entry)
  local wasShown = view.entry == entry
  local isForgotten, message = pcall(function()
    local hadAmounts = ns.forgetEnd(tracker, entry)
    if wasShown then
      view.leave()
      measureInPlace()
    elseif hadAmounts and showsPresent() then
      draw()
    end
  end)
  local isClosed, otherMessage = pcall(function()
    if wasShown and session and ns.isLootOpen(entry) then
      ns.leadLoot()
    else
      ns.closeLoot(entry)
    end
  end)
  if not (isForgotten and isClosed) then
    error(isForgotten and otherMessage or message, 0)
  end
end

-- For the line in the chat after a login, and for the button and the entry at the minimap. Never goes by what was drawn
-- last, because a closed window draws nothing. Core.lua says what the fields hold.
function ns.getGoldStatus()
  local status = { isOpen = tracker:IsShown(), hasSession = session ~= nil }
  if session then
    local now = GetTime()
    local perHour = ns.getPerHour(session, now)
    status.isPaused = session.runningSince == nil
    status.number = perHour and GetMoneyString(perHour, true) or ns.FIRST_MINUTE_WORDS
    status.seconds = ns.getSeconds(session, now)
    status.notes = { getItemsNote(next(session.waiting) ~= nil) } -- empty for nil
    if session.isIncomplete then
      table.insert(status.notes, 1, INCOMPLETE)
    end
  end
  return status
end

ns.main = {
  word = "gold tracker", title = TITLE, toggle = ns.toggleTracker, getStatus = ns.getGoldStatus,
  isShown = function() return tracker:IsShown() end,
}
ns.createMinimapButton("Interface\\Icons\\INV_Misc_Coin_01", 157) -- to the left of where the XP tracker has its button

-- The saved session

-- The finished sessions of all characters. GoldSession.lua says what an entry holds.
ns.whenSaved(function()
  GoldStacksDB.history = ns.reopenHistory(GoldStacksDB.history, { "copper" })
end)

-- A damaged session counts as none instead of raising an error. Asks only for what the counting needs: a session goes
-- on without the rest, and ns.reopenLines, ns.reopenSums and ns.reopenSession see to what is damaged in that.
local function isUsable(saved)
  if type(saved) ~= "table" or type(saved.waiting) ~= "table" then return false end
  for link, count in pairs(saved.waiting) do
    if type(link) ~= "string" or not ns.isAmount(count) then return false end
  end
  return ns.isAmount(saved.activeSeconds) and ns.isAmount(saved.coins) and ns.isAmount(saved.items)
end

-- Returns whether there is a session that reopenLines has to go over.
local function openSaved(isLogin, isReload)
  -- Any other loading screen: the session just goes on.
  if not isLogin and not isReload then return false end

  local saved = GoldStacksCharacterDB.session
  if isUsable(saved) then
    ns.reopenSession(saved, GetTime(), isReload)
    session = saved
    listen()
  end
  ns.openAsLeft(tracker, GoldStacksCharacterDB, session ~= nil)
  return session ~= nil
end

-- The lines of the saved session, then the sums of its items, which may need the lines, and only then the prices that
-- have arrived meanwhile, because the lines have to be as they were saved. Comes after the window and the events, so
-- that an error in a line costs neither of them, nor what is looted from now on. An item that is not counted here goes
-- on waiting.
local function reopenLines()
  ns.reopenLines(session)
  ns.reopenSums(session)
  -- Not countWaiting: the window is open already, and nothing may light up.
  ns.countWaiting(session, getVendorPrice, getSecondPrice)
  listen()
  measureAndDraw()
end

-- Asks the game for the rarity of each item in the session that an older version has counted without it, and notes what
-- it tells, now or later. Each is asked for once, and until it comes it belongs to the striped piece of the bar.
local function askRarities()
  local waiting = {} -- [item] = its number
  for _, item in ipairs(ns.getUnknownItems(session)) do
    waiting[item] = tonumber(item:match("^item:(%d+)")) -- nil if it has none: no answer could be told from others
  end
  if not next(waiting) then return end

  -- answers: from ns.awaitItems, left out for the first time, when all of them are asked for
  local function ask(answers)
    local hasNew = false
    for item, itemID in pairs(waiting) do
      local isDone = answers and answers[itemID] ~= nil -- also one that the game refuses
      if not answers or answers[itemID] then
        local _, quality = ns.askItem(item)
        if quality then
          ns.setRarity(session, item, quality)
          hasNew, isDone = true, true
        end
      end
      if isDone then
        waiting[item] = nil
      end
    end
    if not next(waiting) then
      ns.awaitItems(tracker)
    end
    if hasNew and showsPresent() then
      drawBar(not answers)
    end
  end
  ns.awaitItems(tracker, ask)
  ask()
end

-- PLAYER_ENTERING_WORLD comes after ADDON_LOADED, so the saved tables are there by then.
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_LOGOUT") -- also before a reload
eventFrame:SetScript("OnEvent", function(_, event, ...)
  if event == "PLAYER_ENTERING_WORLD" then
    local isLogin = ...
    if isLogin then
      ns.tellPaused(ns.getGoldStatus, ns.addon.command)
    end
    local isReopened = openSaved(...)
    ns.askZoneAgain(followZone) -- before the lines: should they fail, the zone still comes a second later
    if isReopened then
      reopenLines()
    end
    followZone() -- after the lines, because another dungeon saves the session with them
    if isReopened then
      askRarities() -- last of all, so that an error in it costs nothing but colors
    end
  elseif event == "ZONE_CHANGED_NEW_AREA" then
    ns.askZoneAgain(followZone)
    followZone()
  elseif event == "PLAYER_LEAVING_WORLD" then -- the time of a loading screen belongs to no zone
    ns.enterZone(session, GetTime())
  elseif event == "PLAYER_LOGOUT" then
    if session then
      ns.closeSession(session, GetTime())
    end
    view.leave() -- so that the form from before is saved
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    local itemID, success = ...
    if success and isWaitingFor(itemID) then -- not for every item that another addon asks for
      queueCount()
    end
  else
    onLootMessage(event, ...)
  end
end)
