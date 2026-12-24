-- Plays on the calendar (Core/StageCalendar.lua) and the Stage view's Schedule page
-- (UI/StageSchedule.lua): through the game's own calendar and through Ultimate Calendar's API.
local test = guardedTest

local SCRIPT = "ROMEO: But soft.\nJULIET: Ay me!"

local function loaded()
  local ns = fresh()
  ns.Store.load({}, {}, "Tester-TestRealm")
  ns.Bus.emit("addon.loaded")
  WORLD.date = { year = 2026, month = 12, monthDay = 25, hour = 18, minute = 5 }
  WORLD.calendarCalls = {}
  return ns
end

local function savedPlay(ns)
  return assert(ns.Store.savePlay(nil, "Romeo and Juliet", ns.Play.parse(SCRIPT)))
end

local function at(day, hour, minute, month, year)
  return { year = year or 2026, month = month or 12, day = day, hour = hour or 19, minute = minute or 30 }
end

-- The calls the calendar got with this name, each as its list of arguments.
local function calls(name)
  local out = {}
  for _, c in ipairs(WORLD.calendarCalls or {}) do
    if c[1] == name then out[#out + 1] = { unpack(c, 2) } end
  end
  return out
end

-- Ultimate Calendar's API as an addon sees it: CreateGameEvent keeps what it was given.
local function ultimate(answer, reason)
  local got = {}
  ClassicCalendar = { API = { VERSION = 3, CreateGameEvent = function(source, info)
    got[#got + 1] = { source = source, info = info }
    return answer, reason
  end } }
  return got
end

test("names are read from what the director typed, each once and never the director", function()
  local ns = loaded()
  local names, dropped = ns.StageCalendar.names("Juliet, romeo Nurse;Tester  Juliet\nFriar-Other Realm 42 ,")
  eq(table.concat(names, " "), "Juliet romeo Nurse Friar-Other Realm")
  eq(dropped, 1, "a word that is not a name")
  local many = {}
  for i = 1, 105 do many[i] = "Actor" .. string.char(97 + i % 26) .. string.char(97 + math.floor(i / 26)) end
  local capped, over = ns.StageCalendar.names(table.concat(many, " "))
  eq(#capped, ns.StageCalendar.MAX_INVITES)
  eq(over, 5)
end)

test("the days run from today into the next year, and stop where the calendar does", function()
  local ns = loaded()
  local days = ns.StageCalendar.days()
  eq(#days, ns.StageCalendar.DAYS_AHEAD + 1)
  eq(days[1].day, 25)
  eq(days[8].year, 2027)
  eq(days[8].month, 1)
  eq(days[8].day, 1)
  eq(ns.StageCalendar.weekday(days[1]), 6, "25 December 2026 is a Friday")
  eq(ns.StageSchedule.dateText(days[1]), "Fri 25 Dec")
  WORLD.maxCreateDate = { year = 2026, month = 12, monthDay = 28 }
  eq(#ns.StageCalendar.days(), 4)
end)

test("the game's calendar is filled in on Schedule and saved on Save", function()
  local ns = loaded()
  local id = savedPlay(ns)
  local what, message = ns.StageCalendar.prepare({ playId = id, title = "", at = at(26), kind = "players",
    names = { "Romeo", "Juliet" }, mayInvite = true })
  eq(what, "ready")
  eq(message, ns.L("STAGE_CAL_READY", 2))
  eq(#calls("CreatePlayerEvent"), 1)
  eq(calls("EventSetTitle")[1][1], "Romeo and Juliet", "an empty title takes the play's name")
  eq(table.concat(calls("EventSetDate")[1], "/"), "12/26/2026")
  eq(table.concat(calls("EventSetTime")[1], ":"), "19:30")
  eq(calls("EventSetDescription")[1][1], ns.L("STAGE_CAL_DESC", "Romeo and Juliet", "ROMEO, JULIET"))
  eq(#calls("EventInvite"), 2)
  eq(#calls("AddEvent"), 0, "nothing reaches the server before Save")
  eq(#ns.Store.showings(), 0)
  local ok = ns.StageCalendar.save()
  truthy(ok)
  eq(#calls("AddEvent"), 1)
  local showing = ns.Store.showings()[1]
  eq(showing.via, "game")
  eq(showing.owner, "Tester-TestRealm")
  eq(table.concat(showing.mods, " "), "Romeo Juliet", "the actors are to be made moderators")
  eq(ns.StageCalendar.prepared(), nil)
end)

test("a guild play is a sign-up event with no invites, and needs a guild", function()
  local ns = loaded()
  local id = savedPlay(ns)
  local spec = { playId = id, title = "Balcony", at = at(26), kind = "guild", names = { "Romeo" }, mayInvite = true }
  local what, message = ns.StageCalendar.prepare(spec)
  eq(what, nil)
  eq(message, ns.L.STAGE_CAL_NO_GUILD)
  IsInGuild = function() return true end
  eq(ns.StageCalendar.prepare(spec), "ready")
  eq(#calls("CreateGuildSignUpEvent"), 1)
  eq(#calls("EventInvite"), 0)
  ns.StageCalendar.save()
  eq(#ns.Store.showings()[1].mods, 0, "nobody to make a moderator on a sign-up event")
  IsInGuild = nil
end)

test("a time gone by, a day too far ahead and a missing play are refused", function()
  local ns = loaded()
  local id = savedPlay(ns)
  local _, past = ns.StageCalendar.prepare({ playId = id, at = at(25, 18, 0) })
  eq(past, ns.L.STAGE_CAL_PAST)
  WORLD.maxCreateDate = { year = 2026, month = 12, monthDay = 28 }
  local _, far = ns.StageCalendar.prepare({ playId = id, at = at(29) })
  eq(far, ns.L.STAGE_CAL_TOO_FAR)
  local _, none = ns.StageCalendar.prepare({ playId = 999, at = at(26) })
  eq(none, ns.L.STAGE_CAL_NO_PLAY)
  local _, bad = ns.StageCalendar.prepare({ playId = id, at = at(32) })
  eq(bad, ns.L.STAGE_CAL_BAD_TIME)
  eq(#calls("CreatePlayerEvent"), 0)
end)

test("Save does nothing to another event opened on the calendar in between", function()
  local ns = loaded()
  local id = savedPlay(ns)
  ns.StageCalendar.prepare({ playId = id, at = at(26), names = {} })
  WORLD.openEvent = { title = "Molten Core" }
  local ok, message = ns.StageCalendar.save()
  eq(ok, nil)
  eq(message, ns.L.STAGE_CAL_LOST)
  eq(#calls("AddEvent"), 0)
end)

test("with Ultimate Calendar its own window opens filled in, with the invites", function()
  local ns = loaded()
  local got = ultimate(true)
  local id = savedPlay(ns)
  eq(ns.StageCalendar.way(), "ultimate")
  local what, message = ns.StageCalendar.prepare({ playId = id, title = "Balcony scene", at = at(27, 20, 0),
    kind = "players", names = { "Romeo" }, mayInvite = true })
  eq(what, "opened")
  eq(message, ns.L("STAGE_CAL_OPENED", 1))
  eq(got[1].source, "Mummer")
  eq(got[1].info.kind, "PLAYER")
  eq(got[1].info.title, "Balcony scene")
  eq(got[1].info.eventType, "MEETING")
  eq(got[1].info.start.day, 27)
  eq(got[1].info.start.hour, 20)
  eq(#calls("CreatePlayerEvent"), 0, "Ultimate Calendar makes the event itself")
  eq(calls("EventInvite")[1][1], "Romeo")
  eq(#calls("AddEvent"), 0, "the player presses Create in Ultimate Calendar")
  eq(ns.Store.showings()[1].via, "ultimate")
  ClassicCalendar = nil
end)

test("Ultimate Calendar's refusal is passed on, and nothing is kept", function()
  local ns = loaded()
  ultimate(nil, "guild events are restricted to officers")
  IsInGuild = function() return true end
  local id = savedPlay(ns)
  local what, message = ns.StageCalendar.prepare({ playId = id, at = at(26), kind = "guild" })
  eq(what, nil)
  eq(message, ns.L("STAGE_CAL_ULTIMATE_REFUSED", "guild events are restricted to officers"))
  eq(#ns.Store.showings(), 0)
  ClassicCalendar, IsInGuild = nil, nil
end)

test("once the calendar has the event, the invited actors are made moderators", function()
  local ns = loaded()
  local id = savedPlay(ns)
  ns.StageCalendar.prepare({ playId = id, title = "Balcony", at = at(26), names = { "Romeo", "Juliet" }, mayInvite = true })
  ns.StageCalendar.save()
  WORLD.openEvent = nil
  WORLD.calendar = {
    { title = "Feast of Winter Veil", calendarType = "HOLIDAY", startTime = { hour = 0, minute = 0 } },
    { title = "Balcony", calendarType = "PLAYER", modStatus = "CREATOR", startTime = { hour = 19, minute = 30 } },
  }
  fire("CALENDAR_UPDATE_EVENT_LIST")
  truthy(ns.Store.showings()[1].seen, "seen on the calendar")
  eq(table.concat(calls("OpenEvent")[1], ","), "0,26,2")
  WORLD.openEvent = { title = "Balcony", time = { year = 2026, month = 12, monthDay = 26, hour = 19, minute = 30 } }
  WORLD.invites = {
    { name = "Tester", inviteIsMine = true, modStatus = "CREATOR" },
    { name = "Romeo-TestRealm", modStatus = "" },
    { name = "Nurse", modStatus = "" },
    { name = "Juliet", modStatus = "MODERATOR" },
  }
  printed()
  fire("CALENDAR_OPEN_EVENT", "PLAYER")
  local mods = calls("EventSetModerator")
  eq(#mods, 1, "only Romeo: the Nurse was not on the list and Juliet already is one")
  eq(mods[1][1], 2)
  eq(#ns.Store.showings()[1].mods, 0)
  eq(#calls("CloseEvent"), 1, "the event this addon opened is closed again")
  truthy(table.concat(printed(), "\n"):find(ns.L("STAGE_CAL_MODS", 1, "Balcony"), 1, true))
  fire("CALENDAR_UPDATE_EVENT_LIST")
  eq(#calls("OpenEvent"), 1, "a finished showing is not opened again")
end)

test("the showings to come are listed soonest first, and those gone by are forgotten", function()
  local ns = loaded()
  local id = savedPlay(ns)
  for _, day in ipairs({ 28, 26 }) do
    ns.StageCalendar.prepare({ playId = id, title = "Day " .. day, at = at(day), names = {} })
    ns.StageCalendar.save()
  end
  ns.Store.addShowing({ owner = "Other-TestRealm", title = "Theirs", at = at(27), kind = "players", names = {}, mods = {},
    via = "game", seen = true })
  local upcoming = ns.StageCalendar.upcoming()
  eq(#upcoming, 2, "only this character's")
  eq(upcoming[1].title, "Day 26")
  eq(ns.StageSchedule.rowText(upcoming[1]), "26 Dec 19:30 Day 26")
  WORLD.date = { year = 2026, month = 12, monthDay = 27, hour = 9, minute = 0 }
  fire("PLAYER_ENTERING_WORLD")
  eq(#ns.Store.showings(), 2, "the one on the 26th is over")
end)

test("saved showings are repaired: a broken one is dropped, a good one kept", function()
  local ns = fresh()
  local db = { showings = {
    { id = 3, owner = "Tester-TestRealm", title = "Balcony", at = at(26), kind = "players", via = "game",
      names = { "Romeo", 5, "" }, mods = { "Romeo" }, seen = 1 },
    { id = 4, owner = "Tester-TestRealm", title = "No time", kind = "players", via = "game" },
    { id = 5, owner = "Tester-TestRealm", title = "Odd", at = at(26), kind = "raid", via = "game" },
  } }
  ns.Store.load(db, {}, "Tester-TestRealm")
  local showings = ns.Store.showings()
  eq(#showings, 1)
  eq(table.concat(showings[1].names, ","), "Romeo")
  eq(showings[1].seen, false)
  eq(db.settings.nextShowing, 4)
end)

test("the Schedule page fills in the event, saves it and lists it", function()
  local ns = loaded()
  savedPlay(ns)
  ns.Window.open("stage", "schedule")
  local V = ns.StageSchedule.widgets()
  truthy(findText(ns.StageView.frame, ns.L.STAGE_CAL_WAY_GAME))
  typeInto(V.invite.edit, "Romeo, Juliet")
  click(V.schedule.frame)
  truthy(findText(ns.StageView.frame, ns.L("STAGE_CAL_READY", 2)))
  truthy(V.save.frame:IsShown())
  eq(table.concat(calls("EventSetTime")[1], ":"), "19:30", "the default time, later today")
  click(V.save.frame)
  eq(#calls("AddEvent"), 1)
  truthy(not V.save.frame:IsShown())
  truthy(findText(ns.StageView.frame, ns.L("STAGE_CAL_ROW", 25, "Dec", "19:30", "Romeo and Juliet")))
end)

test("Add my group puts the group's members in the invite box", function()
  local ns = loaded()
  savedPlay(ns)
  WORLD.group = true
  WORLD.party1 = { name = "Romeo", guid = "Player-1-0002" }
  ns.Window.open("stage", "schedule")
  local V = ns.StageSchedule.widgets()
  typeInto(V.invite.edit, "Juliet")
  click(V.group.frame)
  eq(V.invite:get(), "Juliet, Romeo-TestRealm")
end)

test("a client with no calendar says so, and Schedule waits", function()
  local ns = loaded()
  savedPlay(ns)
  C_Calendar.CreatePlayerEvent = nil
  eq(ns.StageCalendar.way(), nil)
  ns.Window.open("stage", "schedule")
  local V = ns.StageSchedule.widgets()
  truthy(findText(ns.StageView.frame, ns.L.STAGE_CAL_WAY_NONE))
  truthy(not pcall(click, V.schedule.frame), "Schedule cannot be pressed")
  eq(#calls("EventSetTitle"), 0)
end)

test("showings gone by side by side are all forgotten", function()
  local ns = loaded()
  for _, day in ipairs({ 26, 27, 28 }) do
    ns.Store.addShowing({ owner = "Tester-TestRealm", title = "Day " .. day, at = at(day), kind = "players", names = {},
      mods = {}, via = "game", seen = true })
  end
  WORLD.date = { year = 2026, month = 12, monthDay = 29, hour = 9, minute = 0 }
  ns.StageCalendar.prune()
  eq(#ns.Store.showings(), 0, "none skipped")
end)

test("the calendar is asked for its events once a login, not at every loading screen", function()
  local ns = loaded()
  ns.Store.addShowing({ owner = "Tester-TestRealm", title = "Unseen", at = at(28), kind = "players", names = {},
    mods = {}, via = "game", seen = false })
  local asked = 0
  C_Calendar.OpenCalendar = function() asked = asked + 1 end
  for _ = 1, 3 do fire("PLAYER_ENTERING_WORLD") end
  eq(asked, 1)
end)

test("Schedule opens safely without C_DateAndTime, chains moderator promotion, and fits at the narrowest window width", function()
  local ns = loaded()
  local id = savedPlay(ns)
  -- Two showings needing moderator promotion both get processed in sequence.
  ns.StageCalendar.prepare({ playId = id, title = "Show 1", at = at(26), names = { "Romeo" }, mayInvite = true })
  ns.StageCalendar.save()
  ns.StageCalendar.prepare({ playId = id, title = "Show 2", at = at(27), names = { "Juliet" }, mayInvite = true })
  ns.StageCalendar.save()
  WORLD.openEvent = nil
  WORLD.calendar = {
    { title = "Show 1", calendarType = "PLAYER", modStatus = "CREATOR", startTime = { hour = 19, minute = 30 } },
    { title = "Show 2", calendarType = "PLAYER", modStatus = "CREATOR", startTime = { hour = 19, minute = 30 } },
  }
  fire("CALENDAR_UPDATE_EVENT_LIST")
  eq(#calls("OpenEvent"), 1)
  WORLD.openEvent = { title = "Show 1", time = { year = 2026, month = 12, monthDay = 26, hour = 19, minute = 30 } }
  WORLD.invites = { { name = "Romeo", modStatus = "" } }
  fire("CALENDAR_OPEN_EVENT", "PLAYER")
  eq(#calls("OpenEvent"), 2, "second showing opened automatically after closing the first")
  -- Narrowest window (720px): time controls stay inside the schedule frame.
  ns.Window.open("stage", "schedule")
  ns.Window.frame:SetSize(720, 460)
  ns.StageSchedule.layout()
  local V = ns.StageSchedule.widgets()
  truthy(within(V.hour.frame, V.frame), "hour inside frame at 720px")
  truthy(within(V.minute.frame, V.frame), "minute inside frame at 720px")
  truthy(within(V.realm.frame, V.frame), "realm time inside frame at 720px")
  -- Missing C_DateAndTime does not error.
  local savedDT = C_DateAndTime
  C_DateAndTime = nil
  truthy(ns.StageCalendar.now().year >= 1970)
  ns.StageSchedule.refresh()
  C_DateAndTime = savedDT
end)
