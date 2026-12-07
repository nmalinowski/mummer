local _, ns = ...

-- World moments: the time of day, mailboxes, vendors and holidays. Lua 5.1 only.
-- Detector state is run-time only and is set silently on PLAYER_ENTERING_WORLD, so nothing
-- fires for something that was already true when the addon loaded or the world was entered.
local Client, Moments = ns.Client, ns.Moments

local LOGIN_DELAY = 6
local POLL_SECONDS = 30

local function readable(value)
  if _G.issecretvalue and _G.issecretvalue(value) then return false end
  return true
end

-- A string the addon may read, or nil.
local function readString(value)
  local ok, text = pcall(function()
    if type(value) ~= "string" or not readable(value) then return nil end
    return value
  end)
  return ok and text or nil
end

local function containsName(name, wanted)
  if type(wanted) ~= "string" or wanted == "" then return true end
  return name ~= nil and name:lower():find(wanted:lower(), 1, true) ~= nil
end

-- world.timeOfDay -------------------------------------------------------------------------------------

local PARTS = { [6] = "dawn", [12] = "midday", [18] = "dusk", [0] = "midnight" }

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
      local part = PARTS[now]
      if not part then return end
      fire({ timeOfDay = part }, function(filters)
        local wanted = filters and filters.when
        return wanted == nil or wanted == "" or wanted == "any" or wanted == part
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
      if not isInitialLogin then return end
      -- The calendar may need asking for its data before it has any.
      if Client.has("C_Calendar.OpenCalendar") then pcall(C_Calendar.OpenCalendar) end
      Client.after(LOGIN_DELAY, function()
        local titles = holidayTitles()
        if #titles == 0 then return end
        fire({ holiday = titles[1] }, function(filters)
          local wanted = filters and filters.name
          if type(wanted) ~= "string" or wanted == "" then return true end
          for _, title in ipairs(titles) do
            if containsName(title, wanted) then return true end
          end
          return false
        end)
      end)
    end)
  end,
})
