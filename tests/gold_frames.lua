-- What more the tests of the gold tracker need, added to the stand-ins of own_frames.lua and session_frames.lua.
-- Not a test of its own.

local standIns = ...

-- Everything of the game that only the gold tracker needs, for the globals of a test: the words for a length of time,
-- and two of the list of loot, for an item that no vendor buys and for one that is still loading.
function standIns.newGoldGlobals()
  return {
    HOURS_ABBR = "%d |4Hr:Hr;", MINUTES_ABBR = "%d |4Min:Min;", TIME_UNIT_DELIMITER = " ",
    LESS_THAN_ONE_MINUTE = "< 1 minute", ITEM_UNSELLABLE = "No sell price", SEARCH_LOADING_TEXT = "Loading...",
  }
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
