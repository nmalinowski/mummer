local _, ns = ...

-- World moments: the time of day, the weather, mailboxes, vendors, banks, auction houses and
-- holidays. Lua 5.1 only.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for something that was already true when the addon loaded or the world was entered.
local Client, Moments = ns.Client, ns.Moments

local LOGIN_DELAY = 6     -- seconds after login before the holiday look, once the calendar has data
local POLL_SECONDS = 30

-- A string the addon may read, or nil (Client.readString: a hidden value reads as nil).
local readString = Client.readString

local function containsName(name, wanted)
  if type(wanted) ~= "string" or wanted == "" then return true end
  return name ~= nil and name:lower():find(wanted:lower(), 1, true) ~= nil
end

-- world.timeOfDay -------------------------------------------------------------------------------------

local PART_OF_DAY_BY_HOUR = { [6] = "dawn", [12] = "midday", [18] = "dusk", [0] = "midnight" }

local function gameHour()
  local ok, hour = pcall(GetGameTime)
  if ok and type(hour) == "number" then return hour end
end

Moments.define({
  type = "world.timeOfDay", group = "world", family = "milestone", label = "MOMENT_world.timeOfDay",
  sentence = function(filters)
    local part = Moments.filterChoice(filters, "when")
    return ns.L("MOMENT_SENTENCE_world.timeOfDay" .. (part and ("_" .. part) or ""))
  end,
  filters = { { key = "when", kind = "choice", default = "any", choices = { "any", "dawn", "midday", "dusk", "midnight" }, label = "FILTER_when" } },
  available = function() return Client.has("GetGameTime") and Client.has("C_Timer.NewTicker") end,
  start = function(fire)
    local previous   -- the hour at the last look; nil before the world is entered
    Client.listen("PLAYER_ENTERING_WORLD", function() previous = gameHour() end)
    Client.every(POLL_SECONDS, function()
      local now = gameHour()
      local before = previous
      if now then previous = now end
      if before == nil or now == nil or now == before then return end
      local part = PART_OF_DAY_BY_HOUR[now]
      if not part then return end
      fire({ timeOfDay = part }, function(filters)
        local wanted = filters and filters.when
        return wanted == nil or wanted == "" or wanted == "any" or wanted == part
      end)
    end)
  end,
})

-- world.weather -------------------------------------------------------------------------------------

-- Enum.WeatherType by value, and by name where a client answers with the name instead.
local WEATHER_KINDS = { [0] = "clear", [1] = "rain", [2] = "snow", [3] = "sandstorm", [4] = "misc" }
local WEATHER_KINDS_BY_NAME = {
  clear = "clear", rain = "rain", snow = "snow", sandstorm = "sandstorm", miscellaneous = "misc", misc = "misc",
}

local function readWeather()
  local weather = _G.C_Weather
  local get = type(weather) == "table" and rawget(weather, "GetCurrentWeather")
  if type(get) ~= "function" then return nil end
  local ok, info = pcall(get)
  if not ok or Client.isSecret(info) or type(info) ~= "table" then return nil end
  local raw = Client.readable(rawget(info, "type"))
  local kind
  if type(raw) == "number" then
    kind = WEATHER_KINDS[raw]
  elseif type(raw) == "string" then
    kind = WEATHER_KINDS_BY_NAME[raw:lower()]
  end
  if not kind then return nil end
  return kind, Client.readNumber(rawget(info, "intensity"))
end

Moments.define({
  type = "world.weather", group = "world", family = "routine", label = "MOMENT_world.weather",
  sentence = function(filters)
    local kind = Moments.filterChoice(filters, "kind")
    return ns.L("MOMENT_SENTENCE_world.weather" .. (kind and ("_" .. kind) or ""))
  end,
  filters = { { key = "kind", kind = "choice", default = "any",
    choices = { "any", "clear", "rain", "snow", "sandstorm", "misc" }, label = "FILTER_weather" } },
  available = function()
    return Client.supports("WEATHER_CHANGED") and Client.has("C_Weather.GetCurrentWeather")
  end,
  start = function(fire)
    local previous   -- the kind at the last look; nil before the world is entered
    Client.listen("PLAYER_ENTERING_WORLD", function() previous = readWeather() end)
    Client.listen("WEATHER_CHANGED", function()
      local kind, intensity = readWeather()
      if not kind then return end
      local before = previous
      previous = kind
      if before == nil or before == kind then return end
      fire({ weather = kind, weatherIntensity = intensity }, function(filters)
        local wanted = filters and filters.kind
        return wanted == nil or wanted == "" or wanted == "any" or wanted == kind
      end)
    end)
  end,
})

-- world.mailbox ---------------------------------------------------------------------------------------

Moments.define({
  type = "world.mailbox", group = "world", family = "routine", label = "MOMENT_world.mailbox",
  sentence = Moments.plain("MOMENT_SENTENCE_world.mailbox"),
  available = function() return Client.supports("MAIL_SHOW") end,
  start = function(fire)
    Client.listen("MAIL_SHOW", function() fire({}) end)
  end,
})

-- world.vendor ----------------------------------------------------------------------------------------

Moments.define({
  type = "world.vendor", group = "world", family = "target", label = "MOMENT_world.vendor",
  sentence = function(filters)
    local name = Moments.filterText(filters, "name")
    return ns.L("MOMENT_SENTENCE_world.vendor" .. (name and "Named" or ""), name)
  end,
  filters = { { key = "name", kind = "text", default = "", label = "FILTER_name" } },
  available = function() return Client.supports("MERCHANT_SHOW") end,
  start = function(fire)
    Client.listen("MERCHANT_SHOW", function()
      local ok, name = pcall(function() return readString((UnitName("npc"))) end)
      if not ok then name = nil end
      local ctx = {}
      if name and name ~= "" then ctx.targetName, ctx.targetUnit = name, "npc" end
      fire(ctx, function(filters) return containsName(ctx.targetName, filters and filters.name) end)
    end)
  end,
})

-- world.bank -----------------------------------------------------------------------------------------

Moments.define({
  type = "world.bank", group = "world", family = "routine", label = "MOMENT_world.bank",
  sentence = Moments.plain("MOMENT_SENTENCE_world.bank"),
  available = function() return Client.supports("BANKFRAME_OPENED") end,
  start = function(fire)
    Client.listen("BANKFRAME_OPENED", function() fire({}) end)
  end,
})

-- world.auction --------------------------------------------------------------------------------------

Moments.define({
  type = "world.auction", group = "world", family = "routine", label = "MOMENT_world.auction",
  sentence = Moments.plain("MOMENT_SENTENCE_world.auction"),
  -- The Forever client calls this AUCTION_HOUSE_OPENED; retail and classic call it SHOW.
  -- Listen for both where the client accepts them, but only say which one this client has.
  available = function()
    return Client.supports("AUCTION_HOUSE_SHOW") or Client.supports("AUCTION_HOUSE_OPENED")
  end,
  start = function(fire)
    local opened = function() fire({}) end
    -- listen returns false when the client refuses an event, without the availability side effect.
    Client.listen("AUCTION_HOUSE_SHOW", opened)
    Client.listen("AUCTION_HOUSE_OPENED", opened)
  end,
})

-- world.holiday ---------------------------------------------------------------------------------------

-- The titles of the holidays on today's calendar. No data, or any failure, gives what was read so far.
local function holidayTitles()
  local titles = {}
  pcall(function()
    local today = C_DateAndTime.GetCurrentCalendarTime()
    if type(today) ~= "table" then return end
    -- The calendar answers for the month it is showing, so point it at the current one.
    if C_Calendar.SetAbsMonth then C_Calendar.SetAbsMonth(today.month, today.year) end
    for i = 1, tonumber(C_Calendar.GetNumDayEvents(0, today.monthDay)) or 0 do
      local info = C_Calendar.GetDayEvent(0, today.monthDay, i)
      if type(info) == "table" and info.calendarType == "HOLIDAY" then
        local title = readString(info.title)
        if title and title ~= "" then titles[#titles + 1] = title end
      end
    end
  end)
  return titles
end

Moments.define({
  type = "world.holiday", group = "world", family = "milestone", label = "MOMENT_world.holiday",
  sentence = function(filters)
    local name = Moments.filterText(filters, "name")
    return ns.L("MOMENT_SENTENCE_world.holiday" .. (name and "Named" or ""), name)
  end,
  filters = { { key = "name", kind = "text", default = "", label = "FILTER_name" } },
  available = function()
    return Client.supports("PLAYER_ENTERING_WORLD") and Client.has("C_DateAndTime.GetCurrentCalendarTime")
      and Client.has("C_Calendar.GetNumDayEvents") and Client.has("C_Calendar.GetDayEvent")
  end,
  start = function(fire)
    Client.listen("PLAYER_ENTERING_WORLD", function(isInitialLogin)
      if not isInitialLogin or not Moments.wanted("world.holiday") then return end
      -- The calendar may need asking for its data before it has any.
      if Client.has("C_Calendar.OpenCalendar") then pcall(C_Calendar.OpenCalendar) end
      Client.after(LOGIN_DELAY, function()
        if not Moments.wanted("world.holiday") then return end
        local titles = holidayTitles()
        if #titles == 0 then return end
        local ctx = { holiday = titles[1] }
        fire(ctx, function(filters)
          local wanted = filters and filters.name
          if type(wanted) ~= "string" or wanted == "" then
            ctx.holiday = titles[1]
            return true
          end
          for _, title in ipairs(titles) do
            if containsName(title, wanted) then
              ctx.holiday = title
              return true
            end
          end
          return false
        end)
      end)
    end)
  end,
})
