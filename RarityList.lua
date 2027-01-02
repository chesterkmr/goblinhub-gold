-- The list at a piece of the bar in the gold tracker. While the player points at a piece, the others step back, and a
-- moment later the list hangs right at the bar and says what is in that piece: its share, its sum, and a line for each
-- item, the most valuable first. For the coins, and where the items are not known, it has a sentence instead of lines.
-- While it is open, the list and the bar stand still, whatever is looted. It is read once, when it opens, and another
-- piece shows another part of that. RarityBar.lua draws the bar, GoldShares.lua knows what is in it.
-- There is no handler for every frame, and while no list is open nothing runs. Every way to close it is close.

local _, ns = ...
local sizes = ns.sizes

-- Sizes in UI units. Only what the other windows do not have; the rest is in ns.sizes.
local MAX_ROWS, MIN_ROWS = 8, 3 -- in sight. The second where the screen has too little room.
local LEFT_EDGE, RIGHT_EDGE = 12, 28 -- from the edge of the list to what stands in it. The scroll bar is in the second.
local EDGE = 8 -- the same above and below
local PLATE_SIZE, PLATE_BORDER, GAP_AFTER_PLATE = 12, 1, 6 -- the sign in the color of the piece
local GAP_BEFORE_SHARE, GAP_BEFORE_SUM = 8, 16 -- the first grows with the Text Size
local THIN_LINE_HEIGHT = 8
local ICON_SIZE, GAP_BEFORE_NAME = 20, 6
local NAME_WIDTH = 190 -- at most, and its count comes on top. Grows half as fast as the text.
local GAP_BEFORE_COUNT = 4 -- grows with the Text Size
local GAP_BEFORE_VENDOR, GAP_BEFORE_SECOND = 12, 16
local GAP_ABOVE_SENTENCES, GAP_BETWEEN_SENTENCES = 6, 4
local SCREEN_GAP = 4 -- to every edge of the screen
local USUAL_SUM = 888888 -- in copper. There is always room for 88 of each coin.

-- That of our windows, but nothing shines through: the rows of the tracker lie below.
local GROUND = { 0.086, 0.082, 0.09 }
-- How far it stays inside the list, as the ground of the game's tooltips does: Blizzard_SharedXML/Mainline/
-- NineSliceLayouts.lua:267, build 71619, lays it 4 into corners of 7. Their border is a line from 2 to 3 in (measured
-- in the files, 8070606 for top and bottom and 8070610 for the sides).
local GROUND_INSET = 3

-- Times in seconds
local OPEN_SECONDS = 0.2 -- how long the mouse has to be on the bar, so that crossing it opens nothing
local WAY_SECONDS = 0.1 -- at most between two pieces, if the mouse only goes from one to the other
local FADE_SECONDS = 0.1
local LEAVE_SECONDS = 0.33 -- how long the mouse may be away, as for the menus of the game: Blizzard_Menu/Menu.lua:1966
local LOOK_SECONDS = 0.1 -- how often an open list looks where the mouse is

local ROW_TEMPLATE = "GoldStacksLootRowTemplate" -- from LootWindow.xml

local COINS = "Coins"
ns.GROUP_SHARE = "Coins include your group share."
local ONLY_LOOTED = "Only looted coins count, not quests or sales."
local NO_RARITY = "Looted before GoldStacks kept the rarity."
local ITEMS_GONE = "These items were deleted. Only your last 100 sessions keep theirs."

-- key: of a piece, as ns.getPieces has it
local function getPieceName(key)
  if key == "coins" then return COINS end
  if key == "unknown" then return ITEMS end
  return _G["ITEM_QUALITY" .. key .. "_DESC"]
end

-- In full percent. Beside another piece it is never all of it, and never nothing.
local function formatShare(copper, total)
  local percent = copper / total * 100
  if percent < 1 then return "< " .. PERCENTAGE_STRING:format(1) end
  return PERCENTAGE_STRING:format(copper == total and 100 or math.min(99, math.floor(percent + 0.5)))
end

-- Empty for a single piece
local function formatCount(count)
  return count > 1 and "x" .. BreakUpLargeNumbers(count) or ""
end

local function toEights(count)
  return count > 0 and tonumber((((count .. ""):gsub("%d", "8")))) or 0
end

-- Returns a sum that is as wide. All digits are equally wide in the font of a sum, so only how many each coin has
-- counts, and only one of all sums with as many has to be measured.
local function toForm(copper)
  return toEights(math.floor(copper / COPPER_PER_GOLD)) * COPPER_PER_GOLD
    + toEights(math.floor(copper / COPPER_PER_SILVER) % 100) * COPPER_PER_SILVER
    + toEights(copper % COPPER_PER_SILVER)
end

-- window: the tracker, whose bar it is. bar: from ns.createRarityBar
-- getShown(): returns what the bar shows, as ns.readLoot does, and whether the tracker shows a second value for it
-- Returns { close }, which takes the list away at once and lets the bar go on. It can run at any time and as often as
-- needed. Call it before the tracker is measured or drawn anew, and for everything else that the list must not outlast.
function ns.createRarityList(window, bar, getShown)
  local barBox, areas = window.barBox, bar.getAreas()

  local frame = CreateFrame("Frame", nil, window, "TooltipBackdropTemplate")
  frame:Hide()
  frame:SetFrameStrata("HIGH") -- above our other windows
  -- The ground of the template cannot be made solid: its art, Tooltip-NineSlice-Center, has an alpha of 195 of 255
  -- (measured in the file, 8070608), and SetBackdropColor can only take from that. The art is dark too, about 50 of
  -- 255 in the same file, and darkens every color. So it is not shown, and ours lies below everything else, inside the
  -- border.
  frame:SetBackdropColor(0, 0, 0, 0)
  local ground = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
  ground:SetColorTexture(unpack(GROUND))
  ground:SetPoint("TOPLEFT", frame, "TOPLEFT", GROUND_INSET, -GROUND_INSET)
  ground:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -GROUND_INSET, GROUND_INSET)
  -- It takes every click and has no handler for one: the buttons of the tracker lie below it, and a click on an item
  -- must not end a session.
  frame:EnableMouse(true)
  local fadeIn = ns.createFadeIn(frame, FADE_SECONDS)

  local content = CreateFrame("Frame", nil, frame) -- of its own, so that all of it lies above the ground
  content:SetAllPoints(frame)
  local plateBorder = content:CreateTexture(nil, "BACKGROUND")
  plateBorder:SetColorTexture(0, 0, 0)
  plateBorder:SetSize(PLATE_SIZE + 2 * PLATE_BORDER, PLATE_SIZE + 2 * PLATE_BORDER)
  local plate = content:CreateTexture(nil, "ARTWORK")
  plate:SetSize(PLATE_SIZE, PLATE_SIZE)
  plateBorder:SetPoint("CENTER", plate, "CENTER", 0, 0)
  local plateStripes = ns.createStripes(content)
  plateStripes:SetAllPoints(plate)
  local name = content:CreateFontString(nil, "ARTWORK", "GoldStacksFontNormal")
  name:SetPoint("LEFT", plate, "RIGHT", GAP_AFTER_PLATE, 0)
  local share = content:CreateFontString(nil, "ARTWORK", "GoldStacksFontHighlight")
  local sum = content:CreateFontString(nil, "ARTWORK", "GoldStacksFontNumber")
  local vendorHead = content:CreateFontString(nil, "ARTWORK", "GoldStacksFontNormal")

  -- The second sum and the head of its column, which both answer to pointing at a price from TradeSkillMaster
  local headArea = CreateFrame("Frame", nil, content)
  local function hangBeside(part) return ns.hangTooltip(part, frame, ns.BESIDE_WINDOW) end
  ns.explainAuction(headArea, hangBeside, ns.AUCTION_OF_LOOT)
  local secondSum = headArea:CreateFontString(nil, "ARTWORK", "GoldStacksFontNumber")
  local secondHead = headArea:CreateFontString(nil, "ARTWORK", "GoldStacksFontNormal")
  secondHead:SetText(ns.AUCTION)

  local sentences = {} -- in place of the lines, one below the other
  for index = 1, 2 do
    sentences[index] = content:CreateFontString(nil, "ARTWORK", "GoldStacksFontHighlight")
    sentences[index]:SetJustifyH("LEFT")
  end

  local body = CreateFrame("Frame", nil, content) -- the lines with all that belongs to them
  local thinLine = body:CreateTexture(nil, "ARTWORK")
  thinLine:SetAtlas("UI-Character-Info-ScrollLine-Long")
  local list = CreateFrame("Frame", nil, body, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, body, "MinimalScrollBar")
  scrollBar:SetPoint("TOPLEFT", list, "TOPRIGHT", sizes.GAP_BEFORE_SCROLL_BAR, 0)
  scrollBar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", sizes.GAP_BEFORE_SCROLL_BAR, 0)
  scrollBar:SetHideIfUnscrollable(true)
  -- So one notch of the wheel moves one line, like a click on an arrow of the scroll bar. Otherwise it would move two:
  -- Blizzard_SharedXML/Shared/Scroll/ScrollController.lua:88-90, 152-154, ScrollBar.lua:117-119, 309
  list.wheelPanScalar, scrollBar.wheelPanScalar = 1, 1
  local view = CreateScrollBoxListLinearView()

  local ruler = content:CreateFontString(nil, "ARTWORK", "GoldStacksFontHighlightSmall") -- only measures

  -- What is in the list

  -- All of this is read at the opening. [key] = the piece from ns.getPieces, with more fields:
  --   name, share: in words
  --   lines: from ns.listItems, nil where there are none. second: what they bring by their second prices
  --   sentences: what stands there instead of lines
  local pieces
  local hasSecond -- whether there is a second value
  local shown -- the piece that the list shows
  local waiting = {} -- [line] = the number of its item, as long as the game has not told its name
  local isAwaiting = false -- whether the game is asked for names

  local function stopAwaiting()
    if isAwaiting then
      isAwaiting = false
      ns.awaitItems(frame)
    end
  end

  local drawRow

  -- Names that come later. They go into their line, and nothing moves. An item that the game refuses is asked for again
  -- only when the list opens the next time.
  -- answers: from ns.awaitItems
  local function takeNames(answers)
    for line, itemID in pairs(waiting) do
      if answers[itemID] then
        local itemName, _, icon = ns.askItem(line.item)
        line.name, line.icon = itemName, icon
      end
      if line.name or answers[itemID] == false then
        waiting[line] = nil
      end
      local row = line.name and list:FindFrame(line)
      if row then
        drawRow(row, line)
      end
    end
    if not next(waiting) then
      stopAwaiting()
    end
  end

  local function read()
    local loot
    loot, hasSecond = getShown()
    pieces, waiting, isAwaiting = {}, {}, true
    ns.awaitItems(frame, takeNames) -- before the questions, because a name may come inside one
    for _, piece in ipairs(ns.getPieces(loot)) do
      local key = piece.key
      pieces[key] = piece
      piece.name, piece.share = getPieceName(key), formatShare(piece.copper, loot.coins + loot.items)
      if key == "coins" then
        piece.sentences = loot.hasShare and { ns.GROUP_SHARE, ONLY_LOOTED } or { ONLY_LOOTED }
      elseif key == "unknown" then
        piece.sentences = { NO_RARITY }
      elseif not loot.itemSums then
        piece.sentences = { ITEMS_GONE }
      else
        piece.lines, piece.second = ns.listItems(loot, key, ns.askItem), 0
        for _, line in ipairs(piece.lines) do
          piece.second = piece.second + line.second
          if not line.name then
            waiting[line] = tonumber(line.item:match("^item:(%d+)")) -- nil if no answer could be told from others
          end
        end
      end
    end
    if not next(waiting) then
      stopAwaiting()
    end
  end

  -- Measuring, over all pieces, so that the list has the same width for each of them

  local rowWidth, rowHeight -- of what stands in a row
  local vendorWidth, secondWidth -- of the two columns
  local headHeight, columnHeadHeight -- of the line on top, and of the one with the heads of the columns
  local nameLimit -- how wide a name may be alone
  local countRooms -- [a count with all digits 8] = how much room it needs behind a name

  local function getCountRoom(count)
    local form = formatCount(count):gsub("%d", "8")
    if form == "" then return 0 end
    countRooms[form] = countRooms[form] or ns.scale(GAP_BEFORE_COUNT) + ns.measureWidest(name, { form })
    return countRooms[form]
  end

  -- Each name is measured once at most.
  local function getNameWidth(line)
    line.nameWidth = line.nameWidth or math.min(nameLimit, ns.measureWidest(share, { line.name }))
    return line.nameWidth
  end

  -- forms: [a sum from toForm] = true for all sums in the column. words: all that can stand there instead of a sum
  -- heads: the texts above it
  local function measureColumn(forms, words, heads)
    forms[USUAL_SUM] = true
    local sums = {}
    for form in pairs(forms) do
      table.insert(sums, GetMoneyString(form, true))
    end
    return math.max(ns.measureSums(sum, ns.scale(sizes.ROW_TEXT), sums), ns.measureWidest(ruler, words),
      ns.measureWidest(vendorHead, heads))
  end

  local function measure()
    vendorHead:SetFontHeight(ns.getNoteHeight())
    secondHead:SetFontHeight(ns.getNoteHeight())
    headHeight = ns.scale(sizes.ROW_TEXT) + sizes.LINE_PADDING
    columnHeadHeight = ns.getNoteHeight() + sizes.LINE_PADDING
    rowHeight = math.ceil(ns.getRowHeight(sizes.MIN_PLAIN_ROW_HEIGHT)) -- without fractions, as in ns.layOutList
    nameLimit, countRooms = math.ceil(ns.scale(NAME_WIDTH, 0.5)), {}

    local widestHead, widestName, vendorForms, secondForms = 0, 0, {}, {}
    for _, piece in pairs(pieces) do
      widestHead = math.max(widestHead,
        ns.measureWidest(name, { piece.name }) + ns.measureWidest(share, { piece.share }))
      vendorForms[toForm(piece.copper)], secondForms[toForm(piece.second or 0)] = true, true
      for _, line in ipairs(piece.lines or {}) do
        vendorForms[toForm(line.vendor)], secondForms[toForm(line.second)] = true, true
        local countRoom = getCountRoom(line.count)
        if nameLimit + countRoom > widestName then -- or this one cannot be wider than that so far
          -- A name that is missing may be as wide as any, and once it comes, nothing moves any more.
          widestName = math.max(widestName, (line.name and getNameWidth(line) or nameLimit) + countRoom)
        end
      end
    end

    vendorWidth = measureColumn(vendorForms, { ITEM_UNSELLABLE },
      { SELL_PRICE, hasSecond and BATTLE_PET_SOURCE_3 or nil })
    local columns = vendorWidth
    if hasSecond then
      secondWidth = measureColumn(secondForms, { ns.NO_PRICE }, { ns.AUCTION })
      columns = columns + GAP_BEFORE_SECOND + secondWidth
    end
    rowWidth = math.ceil(math.max(
      window.content:GetWidth(), -- so that the values stand in line with those of the tracker
      ICON_SIZE + GAP_BEFORE_NAME + widestName + GAP_BEFORE_VENDOR + columns,
      PLATE_SIZE + GAP_AFTER_PLATE + widestHead + ns.scale(GAP_BEFORE_SHARE) + GAP_BEFORE_SUM + columns
    ))
  end

  -- Writes the sentences of a piece, none for one with lines. top: of the first one, from the upper edge of the list
  -- Returns how high they are.
  local function writeSentences(piece, top)
    local height = 0
    for index, text in ipairs(sentences) do
      local words = piece.sentences and piece.sentences[index]
      text:SetShown(words ~= nil)
      if words then
        height = height + (index > 1 and GAP_BETWEEN_SENTENCES or 0)
        text:SetText(words)
        text:SetWidth(rowWidth)
        text:SetPoint("TOPLEFT", content, "TOPLEFT", LEFT_EDGE, -top - height)
        height = height + text:GetStringHeight()
      end
    end
    return height
  end

  -- Returns where the lines or the sentences of a piece begin, from the upper edge of the list, and how high the list
  -- is with so many of its lines in sight. Also writes its sentences.
  local function getHeights(piece, rowCount)
    local top = EDGE + headHeight + (piece.key == "coins" and 0 or columnHeadHeight)
      + (piece.lines and THIN_LINE_HEIGHT or GAP_ABOVE_SENTENCES)
    return top, top + rowCount * rowHeight + writeSentences(piece, top) + EDGE
  end

  local function countRows(piece)
    return math.min(MAX_ROWS, #(piece.lines or {}))
  end

  local room -- how high the list may be where it hangs

  -- Hangs the list below the bar, or above it where there is no room below, and never over it. The highest list of this
  -- session decides, so that none of them changes the side. Counts in units of UIParent, as our windows do.
  local function place()
    local highest = 0
    for _, piece in pairs(pieces) do
      local _, height = getHeights(piece, countRows(piece))
      highest = math.max(highest, height)
    end
    local box = ns.measureFrame(barBox)
    local below, above = box.bottom - SCREEN_GAP, UIParent:GetHeight() - SCREEN_GAP - box.top
    local isBelow = highest <= below or highest > above and below >= above
    room = isBelow and below or above

    -- In line with the tracker, and further left only as far as the right edge of the screen needs it
    local width = LEFT_EDGE + rowWidth + RIGHT_EDGE
    local left = math.min(ns.measureFrame(window.content).left - LEFT_EDGE, UIParent:GetWidth() - SCREEN_GAP - width)
    frame:SetWidth(width)
    frame:ClearAllPoints()
    frame:SetPoint(isBelow and "TOPLEFT" or "BOTTOMLEFT", barBox, isBelow and "BOTTOMLEFT" or "TOPLEFT",
      math.max(SCREEN_GAP, left) - box.left, 0)
  end

  -- Drawing

  -- How far the first column ends before the last one
  local function getVendorEnd()
    return hasSecond and shown.lines and GAP_BEFORE_SECOND + secondWidth or 0
  end

  local function createRowParts(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", row, "LEFT", sizes.ROW_OVERHANG, 0)
    row.border = row:CreateTexture(nil, "OVERLAY")
    row.border:SetTexture("Interface\\Common\\WhiteIconFrame")
    row.border:SetAllPoints(row.icon)
    row.name = row:CreateFontString(nil, "ARTWORK", "GoldStacksFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", GAP_BEFORE_NAME, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false) -- the client ends a name that is too long with "..."
    row.count = row:CreateFontString(nil, "ARTWORK", "GoldStacksFontNormal")
    row.vendor = row:CreateFontString(nil, "ARTWORK", "GoldStacksFontNumber")
    row.second = row:CreateFontString(nil, "ARTWORK", "GoldStacksFontNumber")
    local strip = ns.createStripFrame(row)
    strip:SetAlpha(sizes.STRIP_ALPHA)
    strip:Hide()
    local function hideStrip() strip:Hide() end

    row:EnableMouseMotion(true) -- no clicks, so they go to the frame of the list
    row:SetScript("OnEnter", function() strip:Show() end)
    row:SetScript("OnLeave", hideStrip)
    row:SetScript("OnHide", hideStrip) -- also when the list takes the row back for another line
    ns.addTooltip(row, hangBeside, function() GameTooltip:SetHyperlink(row.line.item) end, function()
      return row.line.item:find("^item:%d") ~= nil -- or the game could not make a tooltip of it
    end)
    row.isWhole = true -- last, so that a row that an error has left halfway is made anew
  end

  -- Writes a value into its column, or a word in place of 0. right: how far the column ends before the end of the row
  local function drawValue(row, value, copper, word, right)
    value:SetFontObject(copper > 0 and "GoldStacksFontNumber" or "GoldStacksFontHighlightSmall")
    value:SetText(copper > 0 and GetMoneyString(copper, true) or word)
    ns.hangSum(value, ns.scale(sizes.ROW_TEXT), "RIGHT", row, "RIGHT", -sizes.ROW_OVERHANG - right, 0)
  end

  -- The list calls this each time it gives a row to a line.
  function drawRow(row, line)
    if not row.isWhole then
      createRowParts(row)
    end
    row.line = line
    row.icon:SetTexture(line.icon)
    local color = ns.getPieceColor(shown.key)
    row.border:SetVertexColor(color.r, color.g, color.b)
    row.name:SetText(line.name or SEARCH_LOADING_TEXT)
    row.name:SetAlpha(line.name and 1 or sizes.LOADING_ALPHA)
    row.name:SetWidth(line.name and getNameWidth(line) or ns.measureWidest(share, { SEARCH_LOADING_TEXT }))
    row.count:SetText(formatCount(line.count))
    row.count:SetPoint("LEFT", row.name, "RIGHT", ns.scale(GAP_BEFORE_COUNT), 0)
    drawValue(row, row.vendor, line.vendor, ITEM_UNSELLABLE, getVendorEnd())
    row.second:SetShown(hasSecond)
    if hasSecond then
      drawValue(row, row.second, line.second, ns.NO_PRICE, 0)
    end
  end
  view:SetElementInitializer(ROW_TEMPLATE, drawRow)
  ScrollUtil.InitScrollBoxListWithScrollBar(list, scrollBar, view)

  -- Shows this piece, with its lines from the top. Goes by what was read, measured and placed at the opening.
  local function drawPiece(piece)
    list:RemoveDataProvider() -- before the height changes, as in the list of loot
    shown = piece
    local color = ns.getPieceColor(piece.key)
    plate:SetColorTexture(color.r, color.g, color.b)
    plate:SetPoint("LEFT", content, "TOPLEFT", LEFT_EDGE, -EDGE - headHeight / 2)
    plateStripes:SetShown(piece.key == "unknown")
    name:SetText(piece.name)
    share:SetText(piece.share)
    share:SetPoint("LEFT", name, "RIGHT", ns.scale(GAP_BEFORE_SHARE), 0)

    local hasTwoColumns, textHeight = hasSecond and piece.lines ~= nil, ns.scale(sizes.ROW_TEXT)
    local vendorRight = -RIGHT_EDGE - getVendorEnd()
    local columnHeadMiddle = -EDGE - headHeight - ns.getNoteHeight() / 2 - 1
    sum:SetText(GetMoneyString(piece.copper, true))
    ns.hangSum(sum, textHeight, "RIGHT", content, "TOPRIGHT", vendorRight, -EDGE - headHeight / 2)
    vendorHead:SetText(hasTwoColumns and BATTLE_PET_SOURCE_3 or SELL_PRICE)
    vendorHead:SetPoint("RIGHT", content, "TOPRIGHT", vendorRight, columnHeadMiddle)
    vendorHead:SetShown(piece.key ~= "coins")
    headArea:SetShown(hasTwoColumns)
    if hasTwoColumns then
      headArea:SetPoint("TOPRIGHT", content, "TOPRIGHT", -RIGHT_EDGE + sizes.ROW_OVERHANG, -EDGE)
      headArea:SetSize(secondWidth + 2 * sizes.ROW_OVERHANG, headHeight + columnHeadHeight)
      secondSum:SetText(GetMoneyString(piece.second, true))
      ns.hangSum(secondSum, textHeight, "RIGHT", content, "TOPRIGHT", -RIGHT_EDGE, -EDGE - headHeight / 2)
      secondHead:SetPoint("RIGHT", content, "TOPRIGHT", -RIGHT_EDGE, columnHeadMiddle)
    end

    local rowCount = countRows(piece)
    local top, height = getHeights(piece, rowCount)
    body:SetShown(piece.lines ~= nil)
    if piece.lines then
      if height > room then -- as many as fit
        rowCount = math.min(rowCount, math.max(MIN_ROWS, math.floor((room - top - EDGE) / rowHeight)))
        top, height = getHeights(piece, rowCount)
      end
      thinLine:SetSize(rowWidth + sizes.ROOM_AFTER_ROW, THIN_LINE_HEIGHT)
      thinLine:SetPoint("TOPLEFT", content, "TOPLEFT", LEFT_EDGE, THIN_LINE_HEIGHT - top)
      view:SetElementExtent(rowHeight)
      view:SetPanExtent(rowHeight)
      list:SetSize(rowWidth + 2 * sizes.ROW_OVERHANG, rowCount * rowHeight)
      list:SetPoint("TOPLEFT", content, "TOPLEFT", LEFT_EDGE - sizes.ROW_OVERHANG, -top)
      list:SetDataProvider(CreateDataProvider(piece.lines))
    end
    frame:SetHeight(height)
  end

  -- Opening and closing

  local lit -- the key of the piece that is pointed at, or while a list is open, of the one that it shows. nil for none
  local visit = 0 -- goes up whenever what waits to open may not open any more: C_Timer.After cannot be taken back
  local cameAt, leftAt -- when the mouse came onto the bar, and when it has left a piece the last time
  local restX, restY -- where the mouse was when something was closed below it
  local ticker, lastOver -- looks where the mouse is while a list is open, and when it was on the bar or the list last

  local function close()
    visit = visit + 1
    if lit then
      restX, restY = GetCursorPosition()
      lit = nil
    end
    if ticker then
      ticker:Cancel()
      ticker = nil
    end
    fadeIn:Stop()
    frame:Hide()
    bar.light(nil)
    bar.hold(false)
    stopAwaiting()
  end

  -- Closes the list once the mouse has been away from it and from the bar for a while. Not by OnLeave, because nothing
  -- says whether each part of the game's scroll bar tells of that, and a list that stays would be worse. While the
  -- player drags the scroll bar, the mouse may be anywhere.
  local function look()
    local isHeld = IsMouseButtonDown("LeftButton") and not ns.isDragging
    if isHeld or barBox:IsMouseOver() or frame:IsMouseOver() then
      lastOver = GetTime()
    elseif GetTime() - lastOver >= LEAVE_SECONDS then
      close()
    end
  end

  -- The bar is held last. So an error on the way leaves a bar that moves. And what closes the list runs before that is
  -- there.
  local function open()
    read()
    if not pieces[lit] then return close() end -- after an error in the counting, bar and items can differ
    measure()
    place()
    drawPiece(pieces[lit])
    lastOver = GetTime()
    ticker = C_Timer.NewTicker(LOOK_SECONDS, look)
    frame:Show()
    fadeIn:Restart()
    bar.hold(true)
  end

  local function enter(key)
    if ns.isDragging then return end
    -- A list that has closed does not come back by itself: when the interface was hidden and comes back, the same piece
    -- lies under the same mouse again.
    if restX then
      local x, y = GetCursorPosition()
      if x == restX and y == restY then return end
      restX, restY = nil, nil
    end

    if frame:IsShown() then
      if key ~= lit and pieces[key] then
        lit = key
        bar.light(key)
        drawPiece(pieces[key])
      end
      return
    end
    local now = GetTime()
    local isOnWay = leftAt ~= nil and now - leftAt < WAY_SECONDS
    if not isOnWay then
      cameAt = now
    end
    lit = key
    bar.light(key, not isOnWay)
    visit = visit + 1
    local thisVisit = visit
    C_Timer.After(math.max(0, cameAt + OPEN_SECONDS - now), function()
      if visit == thisVisit and not ns.isDragging then
        open()
      end
    end)
  end

  local function leave(key)
    if key ~= lit or frame:IsShown() then return end -- an open list looks for itself
    visit = visit + 1
    lit, leftAt = nil, GetTime()
    bar.light(nil)
  end

  -- Without a handler for the wheel the game would hand it on, in the end to the camera (warcraft.wiki.gg,
  -- UIHANDLER_OnMouseWheel). So these have one also while there is nothing to scroll. The lines do not need it: below
  -- them lies the list of the game with its own.
  local function takeWheel(part)
    part:EnableMouseWheel(true)
    part:SetScript("OnMouseWheel", function(_, value)
      if list:IsVisible() then
        list:OnMouseWheel(value)
      end
    end)
  end
  takeWheel(frame)
  takeWheel(headArea)
  for key, area in pairs(areas) do
    takeWheel(area)
    area:SetScript("OnEnter", function() enter(key) end)
    area:SetScript("OnLeave", function() leave(key) end)
    area:SetScript("OnHide", function() -- with the window, or because the piece has gone
      if key == lit then
        close()
      end
    end)
  end
  frame:SetScript("OnHide", close) -- also when the whole interface is hidden, so that it does not come back with that

  -- Whether the mouse is on an open list. It can lie over another window of ours, where the player does not read then.
  function ns.isOnRarityList()
    return frame:IsVisible() and frame:IsMouseOver()
  end

  return { close = close }
end
