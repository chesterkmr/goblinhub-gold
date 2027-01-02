-- The bar of the gold tracker: a piece for the coins, one for each rarity of the looted items, and a striped one for
-- the items whose rarity nobody knows. Says how they look, lets them glide to new amounts, and lays a frame over each
-- piece that hears where the mouse is. Which pieces there are, and how wide each of them is, comes from GoldShares.lua.
-- RarityList.lua says what happens while the player points at one.
-- Every piece is a bar of its own. It begins at the left end, ends where its piece ends, and lies above all those that
-- end further right. So all ends glide together, and there is never a gap between two pieces.

local _, ns = ...
local sizes = ns.sizes

local MIN_WIDTH = 12 -- of a piece, in UI units, so that the player can point at it
-- The light line at the beginning of a piece, beside the dark one at the end of the piece before. Both are needed: some
-- rarities side by side, such as blue and purple, are equally bright.
local LIGHT_WIDTH, LIGHT_ALPHA = 1, 0.3
local PAUSED = 0.45 -- of each color, while the session is paused. Any darker, blue and purple are lost beside the line.
local UNKNOWN_COLOR = { r = 0.24, g = 0.23, b = 0.21 } -- below the stripes
-- Of the dark veil over all pieces but the one that the player points at, and how long it takes to come
local VEIL_ALPHA, VEIL_SECONDS = 0.55, 0.15
-- The filling of each piece. Not common-stat-bar-white, which ns.createBar takes by itself: its art gets nearly twice
-- as bright from left to right (measured in the file, 8261163), and a status bar cuts its art off at its value, so a
-- piece would be the darker the further left it ends. This bar art of the game is as bright at every place (measured in
-- the file, 2139076) and made to be laid side by side. No file of the game's interface names it, and nobody has seen it
-- in the game. It is known from a list of the client's atlases of build 71139: github.com/Ketho/
-- BlizzardInterfaceResources, branch "forever", Resources/AtlasInfo.lua:6858, tilesHorizontally
local FILLING = "UI-Frame-Bar-Fill-White"

-- From the left: the keys of ns.getPieces. A rarity has its place whatever it is worth, so that the place tells it too.
local KEYS = { "coins", 0, 1, 2, 3, 4, 5, 6, 7, 8, "unknown" }

-- Returns the color of a piece. Ask anew for each drawing, because the player can change the colors of the rarities in
-- the options of the game.
function ns.getPieceColor(key)
  if key == "coins" then return NORMAL_FONT_COLOR end
  if key == "unknown" then return UNKNOWN_COLOR end
  return ColorManager.GetColorDataForItemQuality(key) or HIGHLIGHT_FONT_COLOR
end

-- Returns the stripes that lie over the color of what has no known rarity. Whoever wants them gives them their place.
function ns.createStripes(frame)
  -- All three are needed for tiles instead of one stretched picture: Blizzard_SharedXMLBase/TextureUtil.lua:469-486,
  -- build 71619
  local stripes = frame:CreateTexture(nil, "OVERLAY")
  stripes:SetAtlas("RaidFrame-Shield-Overlay", false, nil, nil, "REPEAT", "REPEAT")
  stripes:SetHorizTile(true)
  stripes:SetVertTile(true)
  return stripes
end

-- Returns the motion that lets a frame come softly. The alpha of the frame itself stays 1, so it is there also if the
-- motion does not run.
function ns.createFadeIn(frame, seconds)
  local motion = frame:CreateAnimationGroup()
  local fade = motion:CreateAnimation("Alpha")
  fade:SetFromAlpha(0)
  fade:SetToAlpha(1)
  fade:SetDuration(seconds)
  fade:SetSmoothing("OUT")
  return motion
end

-- Fills the barBox of a tracker. Whoever hides that hides all of it. Returns {
--   draw(pieces, isPaused, isStill): pieces: from ns.getPieces. isStill: true if nothing may glide. Needs the size of
--     the box.
--   hold(isHeld): true: all ends are in their place at once, and from then on draw only notes what it gets. false: lets
--     go and glides to what was noted last, if anything was. Can be called as often as needed.
--   light(key, isSoft): lets all pieces but this one step back, or while the session is paused gives this one its full
--     color. nil for none. isSoft: true if the others get darker softly and not at once
--   getAreas(): [key] = the frame over the whole height of the box where this piece is, or will be once it has glided
--     there. Hidden without a piece. It hears where the mouse is, and a click goes through it to the window.
-- }
function ns.createRarityBar(window)
  local barBox = window.barBox
  -- nil if the client does not have the art after all: ns.createBar then takes its own, and the bar shows all the same.
  local art = C_Texture.GetAtlasExists(FILLING) and FILLING or nil
  local parts, areas = {}, {}
  for index, key in ipairs(KEYS) do
    local bar = ns.createBar(barBox, #KEYS + 1 - index, art)
    bar:SetPoint("RIGHT", barBox, "RIGHT", -sizes.BAR_INSET, 0)
    local filling = bar:GetStatusBarTexture()
    local light = bar:CreateTexture(nil, "OVERLAY")
    light:SetColorTexture(1, 1, 1, LIGHT_ALPHA)
    light:SetWidth(LIGHT_WIDTH)
    light:SetPoint("TOPLEFT", filling, "TOPRIGHT", 0, 0)
    light:SetPoint("BOTTOMLEFT", filling, "BOTTOMRIGHT", 0, 0)
    parts[index] = { key = key, bar = bar, filling = filling, light = light }

    local area = CreateFrame("Frame", nil, barBox)
    area:SetFrameLevel(barBox:GetFrameLevel() + #KEYS + 2) -- above "Paused" and the veil too
    area:EnableMouseMotion(true)
    areas[key] = area
  end

  local last = parts[#parts]
  local stripes = ns.createStripes(last.bar)
  stripes:SetPoint("BOTTOMRIGHT", last.filling, "BOTTOMRIGHT", 0, 0)
  stripes:AddMaskTexture(barBox.mask)

  -- The veil: a strip from the left end of the bar to the piece that is pointed at, and one from its end to that of the
  -- bar. They hang on the pieces, so they glide with them. At both ends on the last one: any other can be empty.
  local veil = CreateFrame("Frame", nil, barBox)
  veil:SetAllPoints(barBox)
  veil:SetFrameLevel(barBox:GetFrameLevel() + #KEYS + 1)
  veil:Hide()
  local function createVeilStrip()
    local strip = veil:CreateTexture(nil, "ARTWORK")
    strip:SetColorTexture(0, 0, 0, VEIL_ALPHA)
    strip:AddMaskTexture(barBox.mask)
    return strip
  end
  local leftStrip, rightStrip = createVeilStrip(), createVeilStrip()
  leftStrip:SetPoint("TOPLEFT", last.filling, "TOPLEFT", 0, 0)
  rightStrip:SetPoint("BOTTOMRIGHT", last.filling, "BOTTOMRIGHT", 0, 0)
  local veilFadeIn = ns.createFadeIn(veil, VEIL_SECONDS)

  local cover = CreateFrame("Frame", nil, barBox)
  cover:SetAllPoints(barBox)
  cover:SetFrameLevel(barBox:GetFrameLevel() + #KEYS + 1)
  local pausedText = cover:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  pausedText:SetPoint("CENTER", barBox, "CENTER", 0, 0)
  pausedText:SetText(QUEUED_STATUS_SUSPENDED)

  local isDark = false -- whether the session was paused in the last drawing
  local lit -- the key of the piece that is pointed at, nil for none
  local function paint()
    for _, part in ipairs(parts) do
      local color, brightness = ns.getPieceColor(part.key), isDark and part.key ~= lit and PAUSED or 1
      part.bar:SetStatusBarColor(color.r * brightness, color.g * brightness, color.b * brightness)
      if part == last then
        stripes:SetVertexColor(brightness, brightness, brightness)
      end
    end
  end
  EventRegistry:RegisterCallback("ColorManager.OnColorDataUpdated", paint, window)

  -- Draws what goes by lit: the colors, and where the veil is.
  local function drawLight()
    if lit and not areas[lit]:IsShown() then -- the piece has gone meanwhile
      lit = nil
    end
    paint()
    veil:SetShown(lit ~= nil and not isDark)
    for index, part in ipairs(parts) do
      if part.key == lit then
        leftStrip:SetShown(not part.isFirst)
        if not part.isFirst then
          leftStrip:SetPoint("BOTTOMRIGHT", parts[index - 1].filling, "BOTTOMRIGHT", 0, 0)
        end
        rightStrip:SetShown(part.hasNext)
        rightStrip:SetPoint("TOPLEFT", part.filling, "TOPRIGHT", 0, 0)
      end
    end
  end

  local function light(key, isSoft)
    veilFadeIn:Stop()
    lit = key
    drawLight()
    if isSoft then
      veilFadeIn:Restart()
    end
  end

  local isHeld, noted = false, nil -- what draw got while the bar was held: { pieces, isPaused }, nil for nothing

  local function draw(pieces, isPaused, isStill)
    if isHeld then
      noted = { pieces = pieces, isPaused = isPaused }
      return
    end
    local width = barBox:GetWidth() - 2 * sizes.BAR_INSET
    local values = {}
    for index, piece in ipairs(pieces) do
      values[index] = piece.copper
    end
    local widths = ns.getWidths(values, width, MIN_WIDTH)

    local nextPiece, finish = 1, 0 -- finish: where the last one ends, from the left end of the bar
    for _, part in ipairs(parts) do
      local bar, area, start = part.bar, areas[part.key], finish
      local isThere = pieces[nextPiece] ~= nil and pieces[nextPiece].key == part.key
      if isThere then
        finish = start + widths[nextPiece]
        nextPiece = nextPiece + 1
      end
      -- Without a piece it ends with the one before, which hides it. So a new piece grows out of its place and not from
      -- the left end, and the striped one shrinks there once the last of its items has a rarity.
      bar:SetValue(finish / width, Enum.StatusBarInterpolation.ExponentialEaseOut)
      if isStill then
        bar:SetToTargetValue()
      end
      local hasNext = isThere and pieces[nextPiece] ~= nil
      bar.edge:SetShown(hasNext)
      part.light:SetShown(hasNext)
      part.isFirst, part.hasNext = start == 0, hasNext -- for the veil

      area:SetShown(isThere)
      if isThere then -- the two outer ones reach to the ends of the box
        local left = start > 0 and sizes.BAR_INSET + start or 0
        local right = sizes.BAR_INSET + finish + (hasNext and 0 or sizes.BAR_INSET)
        area:SetPoint("TOPLEFT", barBox, "TOPLEFT", left, 0)
        area:SetSize(right - left, barBox:GetHeight())
      end
    end

    -- The stripes begin at the end of the piece before, so that they glide with both ends. If there is none, they begin
    -- at the left end: what the client makes of a part that hangs on a bar without any width is not known.
    if last.isFirst then
      stripes:SetPoint("TOPLEFT", last.filling, "TOPLEFT", 0, 0)
    else
      stripes:SetPoint("TOPLEFT", parts[#parts - 1].filling, "TOPRIGHT", 0, 0)
    end

    isDark = isPaused
    drawLight()
    pausedText:SetFontHeight(ns.getTitleHeight())
    pausedText:SetShown(isPaused)
  end

  local function hold(isNowHeld)
    isHeld = isNowHeld
    if isHeld then
      for _, part in ipairs(parts) do
        part.bar:SetToTargetValue()
      end
    elseif noted then
      local pieces, isPaused = noted.pieces, noted.isPaused
      noted = nil
      draw(pieces, isPaused)
    end
  end

  return { draw = draw, hold = hold, light = light, getAreas = function() return areas end }
end
