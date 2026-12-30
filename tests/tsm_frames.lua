-- This file is the same in all GoblinHub addons that have it.
--
-- What more the tests of prices need, added to the stand-ins of own_frames.lua: what the game tells of an item, and the
-- addon TradeSkillMaster.
-- Not a test of its own.

local standIns = ...

-- What C_Item.GetItemInfo returns for an item that the game has loaded. bindType: a number of Enum.ItemBind
function standIns.tellItem(name, link, quality, price, bindType)
  return name, link, quality, 1, 1, "type", "subtype", 20, "", 1, price, 0, 0, bindType
end

-- The character, if the game hides who that is. Whatever touches it gets an error.
local function stop() error("the addon looks into a hidden value", 2) end
local HIDDEN_GUID = require("ffi").metatype("struct { int unused; }", {
  __eq = stop, __lt = stop, __le = stop, __index = stop, __len = stop, __concat = stop, __call = stop,
})()

-- The addon TradeSkillMaster, and what the game tells about it, for the globals of a test. It is not installed until
-- the test says so. Also returns the addon:
--   isInstalled, isSwitchedOn, isLoading, isLoaded: how the game has it
--   run(): it has loaded, and has a price for Linen Cloth. So it has prices.
--   prices: [name of an item] = what it answers for the price of one, nil for none. A function is called for it.
--   names: [link] = the name of the item, false for a link that it cannot read. A function is called for it. The name
--     of any other link is "i:" and the link.
--   isBroken: true if every question raises an error
--   guid: what UnitGUID returns
--   errors: how many errors it has raised
--   takeCounts(): how often each function was asked since the last time, as "name number, ..."
-- It answers as TradeSkillMaster v4.15.15 does, App/API.lua:279, 323, 535-544. Whatever a test would say inside its
-- functions the addon would swallow, so what must not happen there has to be seen in errors and takeCounts.
function standIns.newTSMGlobals()
  local tsm = { prices = {}, names = {}, errors = 0, guid = "Player-1-00000001" }
  local counts = {}
  local function count(name) counts[name] = (counts[name] or 0) + 1 end

  function tsm.run()
    tsm.isInstalled, tsm.isSwitchedOn, tsm.isLoaded = true, true, true
    tsm.prices["i:2589"] = 22
  end
  function tsm.takeCounts()
    local lines = {}
    for name, times in pairs(counts) do table.insert(lines, name .. " " .. times) end
    table.sort(lines)
    counts = {}
    return table.concat(lines, ", ")
  end

  local function resolve(answer)
    if type(answer) == "function" then return answer() end
    return answer
  end
  local answers = {
    ToItemString = function(link)
      assert(type(link) == "string", "a link has to be a text")
      if tsm.names[link] == nil then return "i:" .. link end
      return resolve(tsm.names[link]) or nil
    end,
    GetCustomPriceValue = function(source, itemString)
      assert(type(itemString) == "string" and itemString:find("^i:"), "must be a TSM item string")
      local price
      if source == "first(DBMarket, DBRegionMarketAvg)" then price = resolve(tsm.prices[itemString]) end
      if price == nil then return nil, "no value" end
      return price
    end,
  }
  local api = {}
  for name, answer in pairs(answers) do
    api[name] = function(...)
      count(name)
      local results = { pcall(answer, ...) }
      if tsm.isBroken or not results[1] then
        tsm.errors = tsm.errors + 1
        error(name .. " has failed")
      end
      return results[2], results[3]
    end
  end

  -- Blizzard_APIDocumentationGenerated/AddOnsDocumentation.lua:32, 98, 322
  local function newQuestion(name, answer)
    return function(addon, ...)
      assert(addon == "TradeSkillMaster", "the addon asks about another addon")
      count(name)
      return answer(...)
    end
  end
  return {
    pcall = pcall, -- for the questions to TradeSkillMaster
    C_AddOns = standIns.strict("C_AddOns", {
      DoesAddOnExist = newQuestion("DoesAddOnExist", function() return tsm.isInstalled or false end),
      IsAddOnLoaded = newQuestion("IsAddOnLoaded", function()
        return tsm.isLoaded or tsm.isLoading or false, tsm.isLoaded or false
      end),
      GetAddOnEnableState = newQuestion("GetAddOnEnableState", function(character)
        assert(tsm.isInstalled, "the addon asks whether an addon is switched on that is not there")
        assert(rawequal(character, tsm.guid) and type(character) == "string", "a character that the game refuses")
        return tsm.isSwitchedOn and 2 or 0
      end),
    }),
    UnitGUID = function(unit)
      assert(unit == "player", "the addon asks for someone else")
      count("UnitGUID")
      return tsm.guid
    end,
    issecretvalue = standIns.isHidden, -- a test that hides the character has its own
    BATTLE_PET_SOURCE_3 = "Vendor", -- in front of the first of two prices
    -- Before it has loaded, there is no such table, or its functions raise errors. The addon has to know that.
    TSM_API = setmetatable({}, {
      __index = function(_, name)
        assert(tsm.isLoaded, "the addon asks TradeSkillMaster before it has loaded")
        return api[name]
      end,
      __newindex = function() error("the addon writes into TSM_API", 2) end,
    }),
  }, tsm
end

-- The addon right after a login, with TSM.lua and other files that need no window. TradeSkillMaster is not installed
-- until the test changes game.tsm, which is what newTSMGlobals returns.
-- files: in the order of the TOC. saved: GoblinHubGoldDB, an empty one if left out
-- Returns { ns, tsm, globals, saved, nextFrame }.
function standIns.newTSMGame(files, saved)
  local globals, tsm = standIns.newTSMGlobals()
  local ns = {}
  local game = { ns = ns, tsm = tsm, globals = globals, saved = saved or {} }
  globals.ipairs, globals.pairs, globals.next, globals.table = ipairs, pairs, next, table
  globals.GoblinHubGoldDB = game.saved
  globals.CreateFrame = function() return { SetScript = function() end } end -- for the events of the bags
  -- It tells the kind of a hidden value too, as the client uses it: Blizzard_SharedXML/Dump.lua:308-312
  function globals.type(value) return rawequal(value, HIDDEN_GUID) and "string" or type(value) end
  function globals.issecretvalue(value)
    standIns.refuseNil(value)
    return rawequal(value, HIDDEN_GUID)
  end
  globals.Enum = standIns.strict("Enum", {
    AddOnEnableState = standIns.strict("Enum.AddOnEnableState", { None = 0, Some = 1, All = 2 }),
    ItemQuality = standIns.strict("Enum.ItemQuality", { Poor = 0 }),
  })
  -- Asking for TSM_API is right also while there is none.
  local known = standIns.strict("_G", globals)
  local environment = setmetatable({}, {
    __index = function(_, name)
      if name == "TSM_API" then return globals.TSM_API end
      return known[name]
    end,
    __newindex = known,
  })

  local after, callBack = standIns.newAfter(function() return 0 end)
  globals.C_Timer = standIns.strict("C_Timer", { After = after })
  local drawn = 0
  function ns.drawOptions() drawn = drawn + 1 end
  -- Returns how often the pages of the options were drawn since the last time, on the next frame and before it.
  function game.nextFrame()
    local drawnBefore = drawn
    callBack()
    local result = ("%d then %d"):format(drawnBefore, drawn - drawnBefore)
    drawn = 0
    return result
  end
  for _, file in ipairs(files) do setfenv(assert(loadfile(file)), environment)("GoblinHubGold", ns) end
  assert(tsm.takeCounts() == "", "asked while the files load")
  return game
end

-- What can be the matter with TradeSkillMaster: [name] = { what is different, the state, what is asked for that }
do
  local ALL_QUESTIONS = "DoesAddOnExist 1, GetAddOnEnableState 1, IsAddOnLoaded 1, UnitGUID 1"
  local WITHOUT_CHARACTER = "DoesAddOnExist 1, IsAddOnLoaded 1, UnitGUID 1"
  standIns.TSM_STATES = {
    ["not installed"] = { {}, "notInstalled", "DoesAddOnExist 1, IsAddOnLoaded 1" },
    ["switched off"] = { { isInstalled = true }, "switchedOff", ALL_QUESTIONS },
    ["switched on, but not loaded"] = { { isInstalled = true, isSwitchedOn = true }, "notLoaded", ALL_QUESTIONS },
    ["still loading"] = {
      { isInstalled = true, isSwitchedOn = true, isLoading = true }, "notLoaded", ALL_QUESTIONS,
    },
    ["not loaded, and the character is hidden"] = {
      { isInstalled = true, guid = HIDDEN_GUID }, "notLoaded", WITHOUT_CHARACTER,
    },
    ["not loaded, and the character is not known"] = {
      { isInstalled = true, hasNoCharacter = true }, "notLoaded", WITHOUT_CHARACTER,
    },
    ["running without prices"] = {
      { isInstalled = true, isSwitchedOn = true, isLoaded = true }, "noPrices",
      "GetCustomPriceValue 4, IsAddOnLoaded 1",
    },
  }
end
-- What it may answer for a price, and none of it is one. A function is called for its answer, which is one here too.
standIns.ODD_PRICES = {
  ["zero"] = 0, ["a negative number"] = -5, ["a fraction"] = 22.5, ["infinity"] = math.huge,
  ["minus infinity"] = -math.huge, ["no number"] = 0 / 0, ["a text"] = "22", ["true"] = true, ["false"] = false,
  ["a table"] = {}, ["a function"] = function() return print end,
}
-- case: one of TSM_STATES
function standIns.enterTSMState(game, case)
  for field, value in pairs(case[1]) do game.tsm[field] = value end
  if game.tsm.hasNoCharacter then game.tsm.guid = nil end
end
