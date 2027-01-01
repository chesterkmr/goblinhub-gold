-- The bar of the gold tracker: a piece for the coins, one for each rarity of the looted items, and a striped one for
-- the items whose rarity nobody knows. Says how they look, lets them glide to new amounts, and lays a frame over each
-- piece that hears where the mouse is. Which pieces there are, and how wide each of them is, comes from GoldShares.lua.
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

-- From the left: the keys of ns.getPieces. A rarity has its place whatever it is worth, so that the place tells it too.
local KEYS = { "coins", 0, 1, 2, 3, 4, 5, 6, 7, 8, "unknown" }

-- Asked anew for each drawing, because the player can change the colors of the rarities in the options of the game.
local function getColor(key)
  if key == "coins" then return NORMAL_FONT_COLOR end
  if key == "unknown" then return UNKNOWN_COLOR end
  return ColorManager.GetColorDataForItemQuality(key) or HIGHLIGHT_FONT_COLOR
end

-- Fills the barBox of a tracker. Whoever hides that hides all of it. Returns {
--   draw(pieces, isPaused, isStill): pieces: from ns.getPieces. isStill: true if nothing may glide. Needs the size of
--     the box.
--   getAreas(): [key] = the frame over the whole height of the box where this piece is, or will be once it has glided
--     there. Hidden without a piece. It hears where the mouse is, and a click goes through it to the window.
-- }
function ns.createRarityBar(window)
  local barBox = window.barBox
  local parts, areas = {}, {}
  for index, key in ipairs(KEYS) do
    local bar = ns.createBar(barBox, #KEYS + 1 - index)
    bar:SetPoint("RIGHT", barBox, "RIGHT", -sizes.BAR_INSET, 0)
    local filling = bar:GetStatusBarTexture()
    local light = bar:CreateTexture(nil, "OVERLAY")
    light:SetColorTexture(1, 1, 1, LIGHT_ALPHA)
    light:SetWidth(LIGHT_WIDTH)
    light:SetPoint("TOPLEFT", filling, "TOPRIGHT", 0, 0)
    light:SetPoint("BOTTOMLEFT", filling, "BOTTOMRIGHT", 0, 0)
    parts[index] = { key = key, bar = bar, light = light }

    local area = CreateFrame("Frame", nil, barBox)
    area:SetFrameLevel(barBox:GetFrameLevel() + #KEYS + 2) -- above "Paused" too
    area:EnableMouseMotion(true)
    areas[key] = area
  end

  -- From the end of the piece before, so that they glide with both ends. All three are needed for tiles instead of one
  -- stretched picture: Blizzard_SharedXMLBase/TextureUtil.lua:469-486, build 71619
  local before, last = parts[#parts - 1].bar, parts[#parts].bar
  local stripes = last:CreateTexture(nil, "OVERLAY")
  stripes:SetAtlas("RaidFrame-Shield-Overlay", false, nil, nil, "REPEAT", "REPEAT")
  stripes:SetHorizTile(true)
  stripes:SetVertTile(true)
  stripes:SetPoint("TOPLEFT", before:GetStatusBarTexture(), "TOPRIGHT", 0, 0)
  stripes:SetPoint("BOTTOMRIGHT", last:GetStatusBarTexture(), "BOTTOMRIGHT", 0, 0)
  stripes:AddMaskTexture(barBox.mask)

  local cover = CreateFrame("Frame", nil, barBox)
  cover:SetAllPoints(barBox)
  cover:SetFrameLevel(barBox:GetFrameLevel() + #KEYS + 1)
  local pausedText = cover:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  pausedText:SetPoint("CENTER", barBox, "CENTER", 0, 0)
  pausedText:SetText(QUEUED_STATUS_SUSPENDED)

  local brightness = 1 -- of all colors, as it was drawn last
  local function paint()
    for _, part in ipairs(parts) do
      local color = getColor(part.key)
      part.bar:SetStatusBarColor(color.r * brightness, color.g * brightness, color.b * brightness)
    end
    stripes:SetVertexColor(brightness, brightness, brightness)
  end
  EventRegistry:RegisterCallback("ColorManager.OnColorDataUpdated", paint, window)

  local function draw(pieces, isPaused, isStill)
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

      area:SetShown(isThere)
      if isThere then -- the two outer ones reach to the ends of the box
        local left = start > 0 and sizes.BAR_INSET + start or 0
        local right = sizes.BAR_INSET + finish + (hasNext and 0 or sizes.BAR_INSET)
        area:SetPoint("TOPLEFT", barBox, "TOPLEFT", left, 0)
        area:SetSize(right - left, barBox:GetHeight())
      end
    end

    brightness = isPaused and PAUSED or 1
    paint()
    pausedText:SetFontHeight(ns.getTitleHeight())
    pausedText:SetShown(isPaused)
  end

  return { draw = draw, getAreas = function() return areas end }
end
