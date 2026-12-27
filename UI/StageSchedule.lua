local _, ns = ...

-- The Stage view's Schedule page: put a play on the calendar (Core/StageCalendar.lua).
--   Left: the showings to come; clicking one offers to fill the form from it, stage its play or
--   forget it.
--   Right: which play, the event's title, the day and the time (realm time), who it is for (the
--   players named, or the guild), the names to invite with Add my group, and whether the actors
--   may invite more people. Then Schedule, and for the game's own calendar, Save to calendar.
-- Lua 5.1 only.
local Schedule = {}
local UI = ns.UI
local Theme = ns.Theme
local L = ns.L

local LIST_W = 150
local PLAY_W = 190
local DAY_W = 140
local CLOCK_W = 70
local LABEL_W = 90            -- the form's labels, left of their fields

local V = {}
local form = { kind = "players", mayInvite = false, hour = 19, minute = 30 }

local WEEKDAY_KEYS = { "STAGE_DAY_1", "STAGE_DAY_2", "STAGE_DAY_3", "STAGE_DAY_4", "STAGE_DAY_5", "STAGE_DAY_6",
  "STAGE_DAY_7" }
local MONTH_KEYS = { "STAGE_MONTH_1", "STAGE_MONTH_2", "STAGE_MONTH_3", "STAGE_MONTH_4", "STAGE_MONTH_5",
  "STAGE_MONTH_6", "STAGE_MONTH_7", "STAGE_MONTH_8", "STAGE_MONTH_9", "STAGE_MONTH_10", "STAGE_MONTH_11",
  "STAGE_MONTH_12" }

local function cal() return ns.StageCalendar end
local function inert(s) return ns.ScenePage.inert(s) end
local function dayKey(d) return string.format("%04d-%02d-%02d", d.year, d.month, d.day) end

-- "Thu 25 Dec"
function Schedule.dateText(d)
  return L("STAGE_DATE", L[WEEKDAY_KEYS[cal().weekday(d)]], d.day, L[MONTH_KEYS[d.month]])
end

function Schedule.timeText(at) return L("STAGE_TIME", at.hour, at.minute) end

----------------------------------------------------------------------------------------------------
-- The form's choices
----------------------------------------------------------------------------------------------------

local function playOptions()
  local options = {}
  for _, play in ipairs(ns.Store.plays()) do options[#options + 1] = { value = play.id, text = inert(play.name) } end
  table.sort(options, function(a, b) return a.text:lower() < b.text:lower() end)
  return options
end

local function dayOptions()
  local options = {}
  for i, d in ipairs(cal().days()) do
    local text = (i == 1 and L.STAGE_TODAY) or (i == 2 and L.STAGE_TOMORROW) or Schedule.dateText(d)
    options[#options + 1] = { value = dayKey(d), text = text, day = d }
  end
  return options
end

local function hourOptions()
  local options = {}
  for h = 0, 23 do options[#options + 1] = { value = h, text = string.format("%02d", h) } end
  return options
end

local function minuteOptions()
  local options = {}
  for _, m in ipairs(cal().MINUTES) do options[#options + 1] = { value = m, text = string.format("%02d", m) } end
  return options
end

local function kindOptions()
  return { { value = "players", text = L.STAGE_CAL_FOR_PLAYERS }, { value = "guild", text = L.STAGE_CAL_FOR_GUILD } }
end

-- The day chosen, or the first one offered when the chosen day has gone by. Also returns options.
local function chosenDay()
  local options = dayOptions()
  for _, option in ipairs(options) do if option.value == form.day then return option.day, options end end
  form.day = options[1] and options[1].value
  return options[1] and options[1].day, options
end

local function spec()
  local d = chosenDay()
  return {
    playId = form.playId, title = V.title:get(), kind = form.kind, mayInvite = form.mayInvite,
    names = cal().names(V.invite:get()),
    at = d and { year = d.year, month = d.month, day = d.day, hour = form.hour, minute = form.minute },
  }
end

----------------------------------------------------------------------------------------------------
-- Actions
----------------------------------------------------------------------------------------------------

local function say(text, bad)
  V.status:setText(text or "")
  V.status:setColor(bad and "danger" or "muted")
end

local function addGroup()
  local names = cal().names(V.invite:get())
  for _, member in ipairs(ns.Comm.roster()) do names[#names + 1] = member.name end
  local kept = cal().names(table.concat(names, ", "))
  V.invite:set(table.concat(kept, ", "))
end

local function schedule()
  local what, message = cal().prepare(spec())
  say(message, not what)
  if what ~= "ready" then Schedule.refresh() end
end

local function saveToCalendar()
  local ok, message = cal().save()
  say(message, not ok)
  if not ok then Schedule.refresh() end
end

local function fillFrom(showing)
  form.playId, form.kind = showing.playId, showing.kind
  form.day, form.hour, form.minute = dayKey(showing.at), showing.at.hour, showing.at.minute
  form.mayInvite = #showing.mods > 0
  V.title:set(showing.title)
  V.invite:set(table.concat(showing.names, ", "))
  say("")
  Schedule.refresh()
end

local function showingMenu(showing, row)
  local entries = {
    { text = L.STAGE_CAL_USE, onClick = function() fillFrom(showing) end },
  }
  if showing.playId and ns.Store.play(showing.playId) then
    entries[#entries + 1] = { text = L.STAGE_CAL_OPEN_PLAY, onClick = function()
      ns.StageView.select(showing.playId)
      ns.StageView.page("plays")
    end }
  end
  entries[#entries + 1] = { divider = true }
  entries[#entries + 1] = { text = L.STAGE_CAL_FORGET, onClick = function() ns.Store.forgetShowing(showing.id) end }
  UI.Menu.open(row, entries)
end

----------------------------------------------------------------------------------------------------
-- The list of showings
----------------------------------------------------------------------------------------------------

local function createRow(row)
  row.text = row:CreateFontString(nil, "OVERLAY")
  row.text:SetWordWrap(false)
  row.text:SetJustifyH("LEFT")
end

-- "25 Dec 19:30 Romeo and Juliet", grayed until the server shows it on the calendar.
function Schedule.rowText(showing)
  return L("STAGE_CAL_ROW", showing.at.day, L[MONTH_KEYS[showing.at.month]], Schedule.timeText(showing.at),
    inert(showing.title))
end

local function renderRow(row, showing)
  local gap = Theme.metric("gap")
  UI.font(row.text, "body")
  row.text:ClearAllPoints()
  row.text:SetPoint("LEFT", row, "LEFT", gap, 0)
  row.text:SetPoint("RIGHT", row, "RIGHT", -gap, 0)
  row.text:SetText(Schedule.rowText(showing))
  row.text:SetTextColor(Theme.color(showing.seen and "ink" or "muted"))
end

----------------------------------------------------------------------------------------------------
-- Painting
----------------------------------------------------------------------------------------------------

local WAY_KEYS = { ultimate = "STAGE_CAL_WAY_ULTIMATE", game = "STAGE_CAL_WAY_GAME" }

local function wayText(way)
  return way and L[WAY_KEYS[way]] or L.STAGE_CAL_WAY_NONE
end

local function paintForm(way)
  local plays = playOptions()
  if not (form.playId and ns.Store.play(form.playId)) then form.playId = plays[1] and plays[1].value end
  V.play:setOptions(plays)
  V.play:set(form.playId)
  local _, days = chosenDay()
  V.day:setOptions(days)
  V.day:set(form.day)
  V.hour:set(form.hour)
  V.minute:set(form.minute)
  V.kind:set(form.kind)
  local players = form.kind == "players"
  V.invite:setEnabled(players)
  V.group:setEnabled(players)
  V.mayInvite:setEnabled(players)
  V.mayInvite:set(players and form.mayInvite)
  V.schedule:setEnabled(way ~= nil and form.playId ~= nil and cal().prepared() == nil)
  V.save.frame:SetShown(cal().prepared() ~= nil)
  V.cancel.frame:SetShown(cal().prepared() ~= nil)
  V.way:setText(wayText(way))
end

function Schedule.refresh()
  if not V.frame then return end
  V.list:setItems(cal().upcoming())
  paintForm(cal().way())
end

----------------------------------------------------------------------------------------------------
-- Layout and building
----------------------------------------------------------------------------------------------------

local function put(widget, point, relative, relativePoint, x, y)
  widget.frame:ClearAllPoints()
  widget.frame:SetPoint(point, relative, relativePoint, x or 0, y or 0)
end

local function also(widget, point, relative, relativePoint, x, y)
  widget.frame:SetPoint(point, relative, relativePoint, x or 0, y or 0)
end

-- One row of the form under the one before: label on the left, the field after it.
local function formRow(label, field, above, gap, row)
  put(label, "TOPLEFT", above, "BOTTOMLEFT", 0, -gap)
  label.frame:SetHeight(row)
  put(field, "LEFT", label.frame, "LEFT", LABEL_W, 0)
end

function Schedule.layout()
  local p = V.frame
  local gap, row = Theme.metric("gap"), Theme.metric("row")
  local left = LIST_W + gap * 2
  local rowW = math.max(LABEL_W + 80, (p:GetWidth() or 0) - left)
  put(V.listHead, "TOPLEFT", p, "TOPLEFT")
  put(V.list, "TOPLEFT", V.listHead.frame, "BOTTOMLEFT", 0, -gap / 2)
  also(V.list, "BOTTOMLEFT", p, "BOTTOMLEFT")
  V.list.frame:SetWidth(LIST_W)
  put(V.playLabel, "TOPLEFT", p, "TOPLEFT", left, 0)
  V.playLabel.frame:SetHeight(row)
  put(V.play, "LEFT", V.playLabel.frame, "LEFT", LABEL_W, 0)
  formRow(V.titleLabel, V.title, V.playLabel.frame, gap, row)
  also(V.title, "RIGHT", V.titleLabel.frame, "LEFT", rowW, 0)
  formRow(V.whenLabel, V.day, V.titleLabel.frame, gap, row)
  local avail = (p:GetWidth() or 0) - left - LABEL_W
  local inlineW = DAY_W + gap + CLOCK_W + gap / 2 + CLOCK_W + gap + (V.realm.frame:GetWidth() or 60)
  if avail > 0 and inlineW > avail then
    put(V.hour, "TOPLEFT", V.day.frame, "BOTTOMLEFT", 0, -gap)
    put(V.minute, "LEFT", V.hour.frame, "RIGHT", gap / 2, 0)
    put(V.realm, "LEFT", V.minute.frame, "RIGHT", gap, 0)
    put(V.kindLabel, "TOPLEFT", V.whenLabel.frame, "BOTTOMLEFT", 0, -(row + gap * 2))
    V.kindLabel.frame:SetHeight(row)
    put(V.kind, "LEFT", V.kindLabel.frame, "LEFT", LABEL_W, 0)
  else
    put(V.hour, "LEFT", V.day.frame, "RIGHT", gap, 0)
    put(V.minute, "LEFT", V.hour.frame, "RIGHT", gap / 2, 0)
    put(V.realm, "LEFT", V.minute.frame, "RIGHT", gap, 0)
    formRow(V.kindLabel, V.kind, V.whenLabel.frame, gap, row)
  end
  formRow(V.inviteLabel, V.invite, V.kindLabel.frame, gap, row)
  put(V.group, "TOPRIGHT", V.inviteLabel.frame, "TOPLEFT", rowW, 0)
  also(V.invite, "RIGHT", V.group.frame, "LEFT", -gap, 0)
  put(V.mayInvite, "TOPLEFT", V.inviteLabel.frame, "BOTTOMLEFT", LABEL_W, -gap)
  put(V.way, "TOPLEFT", V.mayInvite.frame, "BOTTOMLEFT", -LABEL_W, -gap)
  also(V.way, "TOPRIGHT", V.mayInvite.frame, "BOTTOMLEFT", rowW - LABEL_W, -gap)
  V.way:fit()
  put(V.schedule, "BOTTOMRIGHT", p, "BOTTOMRIGHT")
  put(V.save, "RIGHT", V.schedule.frame, "LEFT", -gap, 0)
  put(V.cancel, "RIGHT", V.save.frame, "LEFT", -gap, 0)
  put(V.status, "BOTTOMLEFT", p, "BOTTOMLEFT", left, row + gap)
  also(V.status, "BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, row + gap)
end

local function label(p, text) return UI.Label(p, { text = text, font = "body", color = "muted" }) end

local function buildFields(p)
  V.playLabel = label(p, L.STAGE_CAL_PLAY)
  V.play = UI.Dropdown(p, { options = playOptions, width = PLAY_W, onChange = function(v) form.playId = v end })
  V.titleLabel = label(p, L.STAGE_CAL_TITLE)
  V.title = UI.Edit(p, { placeholder = L.STAGE_CAL_TITLE_HINT, maxBytes = cal().TITLE_MAX })
  V.whenLabel = label(p, L.STAGE_CAL_WHEN)
  V.day = UI.Dropdown(p, { options = dayOptions, width = DAY_W, onChange = function(v) form.day = v end })
  V.hour = UI.Dropdown(p, { options = hourOptions(), width = CLOCK_W, onChange = function(v) form.hour = v end })
  V.minute = UI.Dropdown(p, { options = minuteOptions(), width = CLOCK_W, onChange = function(v) form.minute = v end })
  V.realm = UI.Label(p, { text = L.STAGE_CAL_REALM_TIME, font = "small", color = "muted" })
  V.kindLabel = label(p, L.STAGE_CAL_FOR)
  V.kind = UI.Dropdown(p, { options = kindOptions(), width = PLAY_W,
    onChange = function(v) form.kind = v; Schedule.refresh() end })
  V.inviteLabel = label(p, L.STAGE_CAL_INVITE)
  V.invite = UI.Edit(p, { placeholder = L.STAGE_CAL_INVITE_HINT, maxBytes = 2000 })
  V.group = UI.Button(p, { kind = "plain", text = L.STAGE_CAL_ADD_GROUP, onClick = addGroup })
  V.mayInvite = UI.Check(p, { label = L.STAGE_CAL_MAY_INVITE, tooltip = L.STAGE_CAL_MAY_INVITE_TIP,
    onChange = function(on) form.mayInvite = on end })
end

function Schedule.build(parent)
  local p = CreateFrame("Frame", nil, parent)
  V.frame = p
  V.listHead = UI.Label(p, { text = L.STAGE_CAL_UPCOMING, font = "head", color = "accent" })
  V.list = UI.List(p, { create = createRow, render = renderRow, empty = L.STAGE_CAL_NONE_YET,
    onClick = function(showing, _, row) showingMenu(showing, row) end })
  buildFields(p)
  V.way = UI.Label(p, { text = "", font = "small", color = "muted", wrap = true })
  V.status = UI.Label(p, { text = "", font = "small", color = "muted" })
  V.schedule = UI.Button(p, { kind = "primary", text = L.STAGE_CAL_SCHEDULE, onClick = schedule })
  V.save = UI.Button(p, { kind = "primary", text = L.STAGE_CAL_SAVE, onClick = saveToCalendar })
  V.cancel = UI.Button(p, { kind = "plain", text = L.CANCEL, onClick = function() cal().cancel(); say("") end })
  return p
end

-- For tests: the form's widgets and what it asks for.
function Schedule.widgets() return V end
function Schedule.spec() return spec() end

ns.Bus.on("stage.calendar", function()
  if V.frame and V.frame:IsVisible() then Schedule.refresh() end
end)

ns.StageSchedule = Schedule
