local _, ns = ...

-- Plays put on the calendar. A director picks a play, a day and an hour, and who it is for: the
-- players they name (who get the calendar's own invites) or their guild (a sign-up event). They
-- can let the invited actors invite more people, which makes them the event's moderators.
--
-- Two ways to make the event, whichever the client has:
--   Ultimate Calendar (Classic Era, Season of Discovery, Burning Crusade Classic, Forever), through
--     its API: it opens its own event window filled in, and the player presses Create there.
--   The game's own calendar (C_Calendar): Prepare fills in the event and its invites; Save puts it
--     on the calendar. Saving needs a key press or click, so it is a second button.
-- Times are calendar time: the realm time the calendar shows, not the computer's clock.
-- Each event made is kept as a showing, so the Stage page lists what is coming, and so the
-- invited actors can be made moderators once the server has the event. Lua 5.1 only.
local Cal = {}

local SOURCE = "Mummer"
Cal.TITLE_MAX = 31        -- the calendar's limit on an event's title, in bytes
local DESC_MAX = 255      -- and on its description
Cal.MAX_INVITES = 100     -- the calendar's limit on one event's invites
Cal.DAYS_AHEAD = 30       -- how far ahead the day list reaches
Cal.MINUTES = { 0, 15, 30, 45 }

local L = ns.L

----------------------------------------------------------------------------------------------------
-- Calendar dates: { year, month, day } and times { year, month, day, hour, minute }
----------------------------------------------------------------------------------------------------

local function daysIn(year, month)
  if month == 2 then
    local leap = year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0)
    return leap and 29 or 28
  end
  return (month == 4 or month == 6 or month == 9 or month == 11) and 30 or 31
end

local function nextDay(d)
  local year, month, day = d.year, d.month, d.day + 1
  if day > daysIn(year, month) then day, month = 1, month + 1 end
  if month > 12 then month, year = 1, year + 1 end
  return { year = year, month = month, day = day }
end

local function dayNumber(d) return (d.year * 100 + d.month) * 100 + d.day end
local function minuteNumber(t) return dayNumber(t) * 10000 + (t.hour or 0) * 100 + (t.minute or 0) end

-- The day of the week, 1 for Sunday to 7 for Saturday.
function Cal.weekday(d)
  local offsets = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 }
  local y = d.month < 3 and d.year - 1 or d.year
  return (y + math.floor(y / 4) - math.floor(y / 100) + math.floor(y / 400) + offsets[d.month] + d.day) % 7 + 1
end

-- Now, in calendar time.
function Cal.now()
  if ns.Client.has("C_DateAndTime.GetCurrentCalendarTime") then
    local ok, t = pcall(C_DateAndTime.GetCurrentCalendarTime)
    if ok and type(t) == "table" and t.year and t.month and t.monthDay then
      return { year = t.year, month = t.month, day = t.monthDay, hour = t.hour or 0, minute = t.minute or 0 }
    end
  end
  local d = type(date) == "function" and date("*t") or nil
  if type(d) == "table" and d.year then
    return { year = d.year, month = d.month, day = d.day, hour = d.hour or 0, minute = d.min or 0 }
  end
  return { year = 1970, month = 1, day = 1, hour = 0, minute = 0 }
end

local function lastBookable()
  if not ns.Client.has("C_Calendar.GetMaxCreateDate") then return nil end
  local ok, max = pcall(C_Calendar.GetMaxCreateDate)
  if not (ok and type(max) == "table" and max.year) then return nil end
  return dayNumber({ year = max.year, month = max.month, day = max.monthDay })
end

-- The days a play can be put on: today and the next DAYS_AHEAD, no later than the calendar allows.
function Cal.days()
  local out, day = {}, Cal.now()
  day = { year = day.year, month = day.month, day = day.day }
  local last = lastBookable()
  for _ = 0, Cal.DAYS_AHEAD do
    if last and dayNumber(day) > last then break end
    out[#out + 1] = day
    day = nextDay(day)
  end
  return out
end

-- Whether that time has not come yet.
function Cal.ahead(at)
  return minuteNumber(at) > minuteNumber(Cal.now())
end

local function validTime(at)
  return type(at) == "table" and type(at.year) == "number" and type(at.month) == "number"
    and at.month >= 1 and at.month <= 12 and type(at.day) == "number" and at.day >= 1
    and at.day <= daysIn(at.year, at.month) and type(at.hour) == "number" and at.hour >= 0 and at.hour <= 23
    and type(at.minute) == "number" and at.minute >= 0 and at.minute <= 59
end
Cal.validTime = validTime

----------------------------------------------------------------------------------------------------
-- Which calendar
----------------------------------------------------------------------------------------------------

local function ultimate()
  local cc = rawget(_G, "ClassicCalendar")
  local api = type(cc) == "table" and cc.API
  if type(api) == "table" and type(api.CreateGameEvent) == "function" then return api end
  return nil
end

local GAME_CALLS = { "C_Calendar.CreatePlayerEvent", "C_Calendar.AddEvent", "C_Calendar.EventSetTitle",
  "C_Calendar.EventSetDate", "C_Calendar.EventSetTime", "C_DateAndTime.GetCurrentCalendarTime" }

local function gameCalendar()
  for _, path in ipairs(GAME_CALLS) do
    if not ns.Client.has(path) then return false end
  end
  return true
end

-- "ultimate" when Ultimate Calendar is installed, "game" for the game's own calendar, or nil when
-- this client has neither.
function Cal.way()
  if ultimate() then return "ultimate" end
  if gameCalendar() then return "game" end
  return nil
end

----------------------------------------------------------------------------------------------------
-- What the director asks for
----------------------------------------------------------------------------------------------------

local function nameKey(name) return (ns.Comm.shortName(name) or name):lower() end

-- The character names in what the director typed (commas, spaces or new lines between them):
-- each once, never the director, at most MAX_INVITES. Returns the names and how many were left out.
function Cal.names(text)
  local out, seen, dropped = {}, { [nameKey(ns.Comm.me())] = true }, 0
  for word in tostring(text or ""):gmatch("[^%s,;]+") do
    local name = word:match("^[^%-%d%p%s][^%s%-]*%-?[^%s%-]*$")
    local key = name and nameKey(name)
    if not name or #name > 64 then
      dropped = dropped + 1
    elseif not seen[key] then
      seen[key] = true
      if #out < Cal.MAX_INVITES then out[#out + 1] = name else dropped = dropped + 1 end
    end
  end
  return out, dropped
end

-- What the event says about the play: its name and its roles, within the calendar's limit.
function Cal.description(play)
  local roles = table.concat(play.roles, ", ")
  return ns.Schema.cut(L("STAGE_CAL_DESC", play.name, roles), DESC_MAX)
end

-- A spec, checked and filled in: { playId, title, at, kind = "players" or "guild", names,
-- mayInvite }. Returns it with its play and description, or nil and a message.
local function checked(spec)
  local play = spec.playId and ns.Store.play(spec.playId)
  if not play then return nil, L.STAGE_CAL_NO_PLAY end
  local title = ns.Schema.cut(ns.Schema.trim(spec.title or ""), Cal.TITLE_MAX)
  if title == "" then title = ns.Schema.cut(play.name, Cal.TITLE_MAX) end
  if not validTime(spec.at) then return nil, L.STAGE_CAL_BAD_TIME end
  if not Cal.ahead(spec.at) then return nil, L.STAGE_CAL_PAST end
  local last = lastBookable()
  if last and dayNumber(spec.at) > last then return nil, L.STAGE_CAL_TOO_FAR end
  local guild = spec.kind == "guild"
  if guild and not (IsInGuild and IsInGuild()) then return nil, L.STAGE_CAL_NO_GUILD end
  return {
    playId = play.id, title = title, at = spec.at, kind = guild and "guild" or "players",
    names = guild and {} or (spec.names or {}), mayInvite = not guild and spec.mayInvite == true,
    description = Cal.description(play),
  }
end

----------------------------------------------------------------------------------------------------
-- Showings: the events made, kept so the page can list them and actors can be made moderators
----------------------------------------------------------------------------------------------------

local function remember(spec, via)
  local id = ns.Store.addShowing({
    owner = ns.Comm.me(), playId = spec.playId, title = spec.title, at = spec.at, kind = spec.kind,
    names = spec.names, mods = spec.mayInvite and spec.names or {}, via = via, seen = false,
  })
  ns.Bus.emit("showing.added", id)
  return id
end

-- This character's showings still to come, the soonest first.
function Cal.upcoming()
  if not ns.Store.ready() then return {} end
  local out, me = {}, ns.Comm.me()
  for _, showing in ipairs(ns.Store.showings()) do
    if showing.owner == me and Cal.ahead(showing.at) then out[#out + 1] = showing end
  end
  table.sort(out, function(a, b) return minuteNumber(a.at) < minuteNumber(b.at) end)
  return out
end

-- Forget the showings that are over, this character's and everyone's.
function Cal.prune()
  if not ns.Store.ready() then return end
  -- Gathered first: forgetting one while going through the list would skip the next.
  local over = {}
  for _, showing in ipairs(ns.Store.showings()) do
    if not Cal.ahead(showing.at) then over[#over + 1] = showing.id end
  end
  for _, id in ipairs(over) do ns.Store.forgetShowing(id) end
end

----------------------------------------------------------------------------------------------------
-- Making the event
----------------------------------------------------------------------------------------------------

local prepared   -- the spec the game's calendar holds filled in, waiting for Save

local function gameType()
  local types = rawget(_G, "Enum") and Enum.CalendarEventType
  return types and types.Meeting or 3
end

local function invite(names)
  if #names == 0 or not ns.Client.has("C_Calendar.EventInvite") then return 0 end
  if ns.Client.has("C_Calendar.CanSendInvite") then
    local ok, can = pcall(C_Calendar.CanSendInvite)
    if not (ok and can) then return 0 end
  end
  local sent = 0
  for _, name in ipairs(names) do
    if pcall(C_Calendar.EventInvite, name) then sent = sent + 1 end
  end
  return sent
end

local function fillGameEvent(spec)
  if spec.kind == "guild" then C_Calendar.CreateGuildSignUpEvent() else C_Calendar.CreatePlayerEvent() end
  C_Calendar.EventSetTitle(spec.title)
  if C_Calendar.EventSetDescription then C_Calendar.EventSetDescription(spec.description) end
  if C_Calendar.EventSetType then C_Calendar.EventSetType(gameType()) end
  C_Calendar.EventSetDate(spec.at.month, spec.at.day, spec.at.year)
  C_Calendar.EventSetTime(spec.at.hour, spec.at.minute)
end

local function prepareGame(spec)
  if spec.kind == "guild" and not ns.Client.has("C_Calendar.CreateGuildSignUpEvent") then
    return nil, L.STAGE_CAL_NO_GUILD_EVENTS
  end
  if not pcall(fillGameEvent, spec) then return nil, L.STAGE_CAL_FAILED end
  spec.invited = invite(spec.names)
  prepared = spec
  ns.Bus.emit("stage.calendar")
  return "ready", L("STAGE_CAL_READY", spec.invited)
end

local function openUltimate(api, spec)
  local ok, done, reason = pcall(api.CreateGameEvent, SOURCE, {
    kind = spec.kind == "guild" and "GUILD_EVENT" or "PLAYER",
    title = spec.title, eventType = "MEETING", description = spec.description,
    start = { year = spec.at.year, month = spec.at.month, day = spec.at.day, hour = spec.at.hour, minute = spec.at.minute },
  })
  if not ok or not done then return nil, L("STAGE_CAL_ULTIMATE_REFUSED", tostring(reason or "")) end
  spec.invited = invite(spec.names)
  remember(spec, "ultimate")
  return "opened", L("STAGE_CAL_OPENED", spec.invited)
end

-- Put a play on the calendar: spec = { playId, title, at, kind, names, mayInvite }. Returns what
-- happened and a message to show: "opened" (Ultimate Calendar's window waits for Create), "ready"
-- (the game's calendar holds it, waiting for Cal.save), or nil when it could not be made.
function Cal.prepare(spec)
  local way = Cal.way()
  if not way then return nil, L.STAGE_CAL_NONE end
  local clean, err = checked(spec or {})
  if not clean then return nil, err end
  prepared = nil
  if way == "ultimate" then return openUltimate(ultimate(), clean) end
  return prepareGame(clean)
end

-- The event filled in on the game's calendar, waiting for Save, or nil.
function Cal.prepared() return prepared end

-- Drop the event waiting for Save.
function Cal.cancel()
  prepared = nil
  ns.Bus.emit("stage.calendar")
end

-- The event the game's calendar has open, or nil.
local function openEvent()
  if not ns.Client.has("C_Calendar.GetEventInfo") then return nil end
  local ok, info = pcall(C_Calendar.GetEventInfo)
  return ok and type(info) == "table" and info or nil
end

-- Save the prepared event on the game's calendar. Call it only from a click: the game asks for one.
-- Returns true and a message, or nil and a message.
function Cal.save()
  local spec = prepared
  if not spec then return nil, L.STAGE_CAL_NOTHING end
  prepared = nil
  local open = openEvent()
  if open and open.title and open.title ~= spec.title then
    ns.Bus.emit("stage.calendar")
    return nil, L.STAGE_CAL_LOST
  end
  local ok = pcall(C_Calendar.AddEvent)
  ns.Bus.emit("stage.calendar")
  if not ok then return nil, L.STAGE_CAL_FAILED end
  remember(spec, "game")
  return true, L.STAGE_CAL_SAVED
end

----------------------------------------------------------------------------------------------------
-- Once the server has the event: mark it seen, and make the invited actors moderators
----------------------------------------------------------------------------------------------------

local opening    -- the showing whose event this addon asked the calendar to open

local function sameTime(event, at)
  local start = event.startTime
  return type(start) == "table" and start.hour == at.hour and start.minute == at.minute
end

local function monthOffset(at)
  local ok, shown = pcall(C_Calendar.GetMonthInfo, 0)
  if not (ok and type(shown) == "table" and shown.year) then return nil end
  return (at.year * 12 + at.month) - (shown.year * 12 + shown.month)
end

-- Where the showing's event is on the calendar: month offset, day and index, or nil.
local function findEvent(showing)
  local offset = monthOffset(showing.at)
  if not offset then return nil end
  local okCount, count = pcall(C_Calendar.GetNumDayEvents, offset, showing.at.day)
  for i = 1, okCount and tonumber(count) or 0 do
    local ok, event = pcall(C_Calendar.GetDayEvent, offset, showing.at.day, i)
    if ok and type(event) == "table" and event.title == showing.title and event.modStatus == "CREATOR"
        and sameTime(event, showing.at) then
      return offset, showing.at.day, i
    end
  end
  return nil
end

local function readyToLook()
  return ns.Client.has("C_Calendar.GetMonthInfo") and ns.Client.has("C_Calendar.GetNumDayEvents")
    and ns.Client.has("C_Calendar.GetDayEvent")
end

-- Look for this character's showings on the calendar. The first that still has actors to make
-- moderators is opened, which the calendar answers with CALENDAR_OPEN_EVENT.
function Cal.look()
  if not readyToLook() then return end
  for _, showing in ipairs(Cal.upcoming()) do
    local offset, day, index = findEvent(showing)
    if offset and not showing.seen then ns.Store.updateShowing(showing.id, { seen = true }) end
    if offset and #showing.mods > 0 and not opening and ns.Client.has("C_Calendar.OpenEvent") then
      opening = showing.id
      if not pcall(C_Calendar.OpenEvent, offset, day, index) then opening = nil end
    end
  end
end

local function showingFor(info)
  local time = info.time
  if not (info.title and type(time) == "table") then return nil end
  for _, showing in ipairs(Cal.upcoming()) do
    local at = showing.at
    if showing.title == info.title and at.year == time.year and at.month == time.month
        and at.day == time.monthDay and at.hour == time.hour and at.minute == time.minute then
      return showing
    end
  end
  return nil
end

-- Make the showing's actors moderators of the open event. Returns how many were asked.
local function promote(showing)
  local wanted = {}
  for _, name in ipairs(showing.mods) do wanted[nameKey(name)] = true end
  local asked = 0
  local okCount, count = pcall(C_Calendar.GetNumInvites)
  for i = 1, okCount and tonumber(count) or 0 do
    local ok, guest = pcall(C_Calendar.EventGetInvite, i)
    if ok and type(guest) == "table" and guest.name and not guest.inviteIsMine and wanted[nameKey(guest.name)]
        and guest.modStatus ~= "MODERATOR" and guest.modStatus ~= "CREATOR" then
      if pcall(C_Calendar.EventSetModerator, i) then asked = asked + 1 end
    end
  end
  return asked
end

local function canPromote()
  return ns.Client.has("C_Calendar.GetNumInvites") and ns.Client.has("C_Calendar.EventGetInvite")
    and ns.Client.has("C_Calendar.EventSetModerator")
end

-- The calendar opened an event: this addon's, or one the player opened. When it is a showing with
-- actors still to make moderators, make them, and close it again if this addon opened it.
function Cal.opened()
  local wasOpening = opening
  opening = nil
  local info = openEvent()
  local showing = info and showingFor(info)
  local promoted = false
  if showing and #showing.mods > 0 and canPromote() then
    local asked = promote(showing)
    ns.Store.updateShowing(showing.id, { mods = {}, seen = true })
    if asked > 0 then print(L("STAGE_CAL_MODS", asked, showing.title)) end
    promoted = true
  end
  local frame = rawget(_G, "CalendarFrame")
  if wasOpening and not (frame and frame:IsShown()) and ns.Client.has("C_Calendar.CloseEvent") then
    pcall(C_Calendar.CloseEvent)
  end
  if wasOpening and promoted then Cal.look() end
end

-- Showings this character still has to see on the calendar or finish.
local function unfinished()
  for _, showing in ipairs(Cal.upcoming()) do
    if not showing.seen or #showing.mods > 0 then return true end
  end
  return false
end

ns.Client.listen("CALENDAR_UPDATE_EVENT_LIST", function() Cal.look() end)
ns.Client.listen("CALENDAR_OPEN_EVENT", function() Cal.opened() end)
-- Once a login: the calendar is asked for its events (which brings CALENDAR_UPDATE_EVENT_LIST)
-- when a showing is still to be seen or finished. A showing put on the calendar later is looked
-- for when the calendar next sends its list.
local askedCalendar = false
ns.Client.listen("PLAYER_ENTERING_WORLD", function()
  Cal.prune()
  if askedCalendar or not unfinished() or not ns.Client.has("C_Calendar.OpenCalendar") then return end
  askedCalendar = true
  pcall(C_Calendar.OpenCalendar)
end)

ns.StageCalendar = Cal
