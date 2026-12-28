local _, ns = ...

-- The Stage view: plays for several players (Core/Play.lua, Core/Stage.lua). Two pages:
--   Plays: the account's plays on the left (+ New play); on the right the one chosen, its name and
--   its script in the text format, what it holds, Save and Delete, Rehearse (alone, as a role or
--   reading it through) and Stage it (offered to the group, with this player as director).
--   Company: the play the player is in: its roles and who plays each (the director clicks a role
--   to cast it from the group), who has joined and has the play, and the ways to go on: the
--   prompter, offering the play again, keeping a copy, leaving or ending it.
--   Schedule: plays put on the calendar for players or the guild (UI/StageSchedule.lua).
-- An edit that is not saved stays when the window closes or another view comes in front, until
-- Save, another play is chosen, or Revert. Built on the window's first use of the view. Lua 5.1 only.
local StageView = {}
local UI = ns.UI
local Theme = ns.Theme
local L = ns.L

local LIST_W = 150
local ROLE_W = 130            -- the rehearse-as dropdown
local SCRIPT_LINES = 12

local V = StageView
local page = "plays"         -- "plays", "company" or "schedule"
local selectedId             -- the play chosen on the Plays page (nil: a new one)
local draft                  -- { id, name, text } while an edit is not saved
local rehearseRole           -- the role index to rehearse as (nil: read it through)
local privateStage = false   -- Stage it starts a private rehearsal in group chat

local function inert(s) return ns.ScenePage.inert(s) end

----------------------------------------------------------------------------------------------------
-- Plays page
----------------------------------------------------------------------------------------------------

local function selected() return selectedId and ns.Store.play(selectedId) or nil end

-- The name and text shown: the draft while there is one, else the chosen play's.
local function shown()
  if draft and draft.id == selectedId then return draft.name, draft.text end
  local play = selected()
  if play then return play.name, ns.Play.text(play) end
  return "", ""
end

local function summaryText(text)
  if ns.Schema.trim(text) == "" then return L.STAGE_SUMMARY_EMPTY end
  local play, notes = ns.Play.parse(text)
  local _, badRow = ns.Play.branches(play)
  if badRow then return L("STAGE_BAD_BRANCH", badRow) end
  local sum = ns.Play.summary(play)
  local out = L("STAGE_SUMMARY", sum.lines, sum.roles, sum.directions, sum.headings)
  if notes.split > 0 then out = out .. " " .. L("STAGE_SUMMARY_SPLIT", notes.split) end
  if notes.dropped > 0 then out = out .. " " .. L("STAGE_SUMMARY_DROPPED", notes.dropped) end
  return out
end

local function roleOptions()
  local options = { { value = 0, text = L.STAGE_READ_THROUGH } }
  local play = selected()
  if play then
    for i, name in ipairs(play.roles) do options[#options + 1] = { value = i, text = L("STAGE_AS_ROLE", inert(name)) } end
  end
  return options
end

local function paintPlays()
  local name, text = shown()
  if V.name:get() ~= name then V.name:set(name) end
  if V.script:get() ~= text then V.script:set(text) end
  V.summary:setText(summaryText(text))
  local play = selected()
  local dirty = draft ~= nil and draft.id == selectedId
  local inSession = ns.Stage.current() ~= nil
  V.save:setEnabled(dirty or not play)
  V.revert:setEnabled(dirty and play ~= nil)
  V.delete:setEnabled(play ~= nil)
  V.direct:setEnabled(play ~= nil and not dirty and not inSession)
  V.rehearse:setEnabled(play ~= nil and not dirty and not inSession)
  if rehearseRole and not (play and play.roles[rehearseRole]) then rehearseRole = nil end
  V.role:setOptions(roleOptions())
  V.role:set(rehearseRole or 0)
  V.role:setEnabled(play ~= nil and not dirty)
  V.accent:set(ns.Store.settings().stageAccent)
  V.tongue:set(ns.Store.settings().stageTongue == true)
  V.private:set(privateStage)
end

local function playItems()
  local items = {}
  for _, play in ipairs(ns.Store.plays()) do items[#items + 1] = play end
  table.sort(items, function(a, b) return a.name:lower() < b.name:lower() end)
  return items
end

local function createPlayRow(row)
  row.sel = row:CreateTexture(nil, "BACKGROUND")
  row.sel:SetAllPoints(row)
  row.text = row:CreateFontString(nil, "OVERLAY")
  row.text:SetWordWrap(false)
  row.text:SetJustifyH("LEFT")
end

local function renderPlayRow(row, play)
  local gap = Theme.metric("gap")
  local on = play.id == selectedId
  if on then UI.fillColor(row.sel, "sel"); row.sel:Show() else row.sel:Hide() end
  UI.font(row.text, "body")
  row.text:ClearAllPoints()
  row.text:SetPoint("LEFT", row, "LEFT", gap, 0)
  row.text:SetPoint("RIGHT", row, "RIGHT", -gap, 0)
  row.text:SetText(inert(play.name))
  row.text:SetTextColor(Theme.color(on and "selInk" or "ink"))
end

local function choose(id)
  if id ~= selectedId then draft = nil end
  selectedId = id
  rehearseRole = nil
  V.error:setText("")
  V.list:setItems(playItems())
  paintPlays()
end

local function edited(scriptChanged)
  draft = { id = selectedId, name = V.name:get(), text = V.script:get() }
  if scriptChanged then V.summary:setText(summaryText(draft.text)) end
  local play = selected()
  V.save:setEnabled(true)
  V.revert:setEnabled(play ~= nil)
  V.direct:setEnabled(false)
  V.rehearse:setEnabled(false)
  V.role:setEnabled(false)
end

local function save()
  local name, text = shown()
  local play = ns.Play.parse(text)
  local id, err = ns.Store.savePlay(selectedId, name, play)
  if not id then V.error:setText(err) return end
  V.error:setText("")
  draft = nil
  selectedId = id
  V.list:setItems(playItems())
  paintPlays()
end

local function newPlay()
  selectedId = nil
  draft = { id = nil, name = "", text = "" }
  V.error:setText("")
  V.list:setItems(playItems())
  paintPlays()
  V.name:focus()
end

-- Add the example play (Data/Plays.lua) to the player's plays, and choose it.
local function addExample()
  local example = ns.Data and ns.Data.ExamplePlay
  if not example then return end
  local id, err = ns.Store.savePlay(nil, example.name, ns.Play.parse(example.text))
  if not id then V.error:setText(err) return end
  V.error:setText("")
  choose(id)
end

local function revert()
  draft = nil
  V.error:setText("")
  paintPlays()
end

local function deletePlay()
  local play = selected()
  if not play then return end
  local id = play.id
  UI.Confirm(L("STAGE_DELETE_CONFIRM", inert(play.name)), L.DELETE, function()
    selectedId, draft = nil, nil
    V.error:setText("")
    ns.Store.deletePlay(id)
    V.list:setItems(playItems())
    paintPlays()
  end)
end

local function startOwn(fn)
  local play = selected()
  if not play then return end
  local ok, err = fn(play)
  if not ok then V.error:setText(err or "") return end
  V.error:setText("")
  ns.Prompter.show()
  page = "company"
  StageView.refresh()
end

----------------------------------------------------------------------------------------------------
-- Company page
----------------------------------------------------------------------------------------------------

local function companyItems()
  local session = ns.Stage.current()
  if not session then return {} end
  local byRole = session.play and ns.Play.summary(session.play).byRole or nil
  local items = { { kind = "head", text = L.STAGE_ROLES } }
  for i, name in ipairs(session.roles) do
    items[#items + 1] = { kind = "role", index = i, role = name, player = session.cast[i],
      lines = byRole and (byRole[i] or 0) or nil }
  end
  if not session.rehearsal then
    items[#items + 1] = { kind = "head", text = L.STAGE_COMPANY }
    local people = {}
    for _, member in ipairs(ns.Comm.roster()) do people[#people + 1] = member.name end
    for _, name in ipairs(people) do
      local status
      if name == session.director then status = L.STAGE_STATUS_DIRECTOR
      elseif session.ready[name] then status = L.STAGE_STATUS_READY
      elseif session.company[name] then status = L.STAGE_STATUS_JOINING
      else status = L.STAGE_STATUS_NOT_JOINED end
      items[#items + 1] = { kind = "member", name = name, status = status }
    end
  end
  return items
end

local function createCompanyRow(row)
  row.stripe = row:CreateTexture(nil, "BACKGROUND")
  row.stripe:SetAllPoints(row)
  row.text = row:CreateFontString(nil, "OVERLAY")
  row.text:SetWordWrap(false)
  row.text:SetJustifyH("LEFT")
  row.side = row:CreateFontString(nil, "OVERLAY")
  row.side:SetWordWrap(false)
  row.side:SetJustifyH("RIGHT")
end

local function companyText(item)
  if item.kind == "head" then return item.text end
  if item.kind == "role" then
    local count = item.lines and L("STAGE_ROLE_LINES", item.lines) or ""
    return inert(item.role) .. (count ~= "" and ("  " .. count) or "")
  end
  return ns.Comm.shortName(item.name)
end

local function companySide(item)
  local session = ns.Stage.current()
  if item.kind == "role" then
    if item.player then return ns.Comm.shortName(item.player) end
    return session and session.rehearsal and L.STAGE_ROLE_GOES_BY or L.STAGE_ROLE_DIRECTOR_READS
  end
  if item.kind == "member" then return item.status end
  return ""
end

local function renderCompanyRow(row, item, index)
  local gap = Theme.metric("gap")
  UI.font(row.text, item.kind == "head" and "head" or "body")
  UI.font(row.side, "small")
  row.stripe:Hide()
  if item.kind ~= "head" and index % 2 == 0 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() end
  row.side:ClearAllPoints()
  row.side:SetPoint("RIGHT", row, "RIGHT", -gap, 0)
  row.side:SetText(companySide(item))
  row.side:SetTextColor(Theme.color(item.kind == "role" and item.player and "accent" or "muted"))
  row.text:ClearAllPoints()
  row.text:SetPoint("LEFT", row, "LEFT", item.kind == "head" and 0 or gap, 0)
  row.text:SetPoint("RIGHT", row.side, "LEFT", -gap, 0)
  row.text:SetText(companyText(item))
  row.text:SetTextColor(Theme.color(item.kind == "head" and "accent" or "ink"))
end

-- The menu of who may play a role: everyone in the group, me first, and nobody.
local function castMenu(item, row)
  local session = ns.Stage.current()
  if not (session and session.isDirector) or session.state == "ended" then return end
  local entries = {}
  local people = session.rehearsal and { { name = ns.Comm.me() } } or ns.Comm.roster()
  for _, member in ipairs(people) do
    local name = member.name
    entries[#entries + 1] = { text = name == ns.Comm.me() and L("STAGE_CAST_ME", ns.Comm.shortName(name)) or ns.Comm.shortName(name),
      checked = session.cast[item.index] == name, onClick = function() ns.Stage.cast(item.index, name) end }
  end
  entries[#entries + 1] = { divider = true }
  entries[#entries + 1] = { text = session.rehearsal and L.STAGE_CAST_NOBODY_REHEARSAL or L.STAGE_CAST_NOBODY,
    checked = session.cast[item.index] == nil, onClick = function() ns.Stage.cast(item.index, nil) end }
  UI.Menu.open(row, entries)
end

local function onCompanyClick(item, _, row)
  if item.kind == "role" then castMenu(item, row) end
end

local STATE_KEYS = { casting = "STAGE_STATE_CASTING", places = "STAGE_STATE_PLACES", playing = "STAGE_STATE_PLAYING",
  paused = "STAGE_STATE_PAUSED", ended = "STAGE_STATE_ENDED" }

-- Who runs the play and what kind it is: "Rehearsal", or "Directed by Romeo", with "Private
-- rehearsal" added when its lines go to group chat. The prompter says the same.
function StageView.whoText(session)
  if session.rehearsal then return L.STAGE_REHEARSAL end
  local who = L("STAGE_DIRECTED_BY", ns.Comm.shortName(session.director))
  if session.private then who = L("STAGE_WITH_KIND", who, L.STAGE_PRIVATE_SUB) end
  return who
end

-- What the leave button says: the director ends the play (or stops a rehearsal), an actor leaves it.
function StageView.leaveText(session)
  if not session.isDirector then return L.STAGE_LEAVE end
  return session.rehearsal and L.STAGE_STOP_REHEARSAL or L.STAGE_END_PLAY
end

-- Leave the play; a director ending one for everyone is asked first.
function StageView.leave()
  local session = ns.Stage.current()
  if not session then return end
  if session.isDirector and not session.rehearsal and session.state ~= "ended" then
    UI.Confirm(L("STAGE_END_CONFIRM", inert(session.name)), L.STAGE_END_PLAY, function() ns.Stage.leave() end)
  else
    ns.Stage.leave()
  end
end

local function stateText(session)
  return L("STAGE_COMPANY_SUB", StageView.whoText(session), L[STATE_KEYS[session.state]])
end

local function paintCompany()
  local session = ns.Stage.current()
  if not session then
    V.companyTitle:setText(L.STAGE_NO_SESSION)
    V.companySub:setText(L.STAGE_NO_SESSION_HINT)
    V.company:setItems({})
    for _, b in ipairs({ V.prompter, V.reoffer, V.keep, V.leave }) do b.frame:Hide() end
    return
  end
  V.companyTitle:setText(inert(session.name))
  V.companySub:setText(stateText(session))
  V.company:setItems(companyItems())
  V.prompter.frame:Show()
  V.leave.frame:Show()
  V.leave:setText(StageView.leaveText(session))
  V.reoffer.frame:SetShown(session.isDirector and not session.rehearsal and session.state ~= "ended")
  V.keep.frame:SetShown(not session.isDirector and session.play ~= nil)
end

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

-- Anchor a widget's frame afresh: put(w, point, relative, relativePoint, x, y) and, for one that
-- spans a width, a second point with also(...).
local function put(widget, point, relative, relativePoint, x, y)
  widget.frame:ClearAllPoints()
  widget.frame:SetPoint(point, relative, relativePoint, x or 0, y or 0)
end

local function also(widget, point, relative, relativePoint, x, y)
  widget.frame:SetPoint(point, relative, relativePoint, x or 0, y or 0)
end

local function fillBelowHeader(page, f, top, pad)
  page:ClearAllPoints()
  page:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -top)
  page:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, pad)
end

local function layoutHeader(f, pad, gap, row)
  put(V.heading, "TOPLEFT", f, "TOPLEFT", pad, -(pad + (row - V.heading.frame:GetHeight()) / 2))
  put(V.tabSchedule, "TOPRIGHT", f, "TOPRIGHT", -pad, -pad)
  put(V.tabCompany, "RIGHT", V.tabSchedule.frame, "LEFT", -gap, 0)
  put(V.tabPlays, "RIGHT", V.tabCompany.frame, "LEFT", -gap, 0)
end

-- The play list, with + New play and + Example play under it.
local function layoutLibrary(p, gap)
  put(V.example, "BOTTOMLEFT", p, "BOTTOMLEFT")
  put(V.newPlay, "BOTTOMLEFT", V.example.frame, "TOPLEFT", 0, gap)
  put(V.list, "TOPLEFT", p, "TOPLEFT")
  also(V.list, "BOTTOMLEFT", V.newPlay.frame, "TOPLEFT", 0, gap)
  V.list.frame:SetWidth(LIST_W)
end

-- The chosen play, top down: its name and the format's help; bottom up: Rehearse and Stage it,
-- Delete and Save, the two choices, the summary. The script takes the room between.
local function layoutEditor(p, gap, row)
  local left = LIST_W + gap * 2
  put(V.name, "TOPLEFT", p, "TOPLEFT", left, 0)
  also(V.name, "TOPRIGHT", p, "TOPRIGHT")
  put(V.help, "TOPLEFT", V.name.frame, "BOTTOMLEFT", 0, -gap)
  also(V.help, "TOPRIGHT", V.name.frame, "BOTTOMRIGHT", 0, -gap)
  V.help:fit()
  put(V.direct, "BOTTOMRIGHT", p, "BOTTOMRIGHT")
  put(V.rehearse, "RIGHT", V.direct.frame, "LEFT", -gap, 0)
  put(V.role, "RIGHT", V.rehearse.frame, "LEFT", -gap, 0)
  put(V.save, "BOTTOMRIGHT", V.direct.frame, "TOPRIGHT", 0, gap)
  put(V.revert, "RIGHT", V.save.frame, "LEFT", -gap, 0)
  put(V.delete, "BOTTOMLEFT", p, "BOTTOMLEFT", left, row + gap)
  put(V.error, "LEFT", V.delete.frame, "RIGHT", gap, 0)
  also(V.error, "RIGHT", V.revert.frame, "LEFT", -gap, 0)
  put(V.accent, "BOTTOMLEFT", V.delete.frame, "TOPLEFT", 0, gap + (row - V.accent.frame:GetHeight()) / 2)
  put(V.private, "LEFT", V.accent.frame, "RIGHT", gap * 2, 0)
  put(V.tongue, "BOTTOMLEFT", V.accent.frame, "TOPLEFT", 0, gap)
  put(V.summary, "BOTTOMLEFT", p, "BOTTOMLEFT", left, 4 * (row + gap))
  also(V.summary, "BOTTOMRIGHT", p, "BOTTOMRIGHT", 0, 4 * (row + gap))
  put(V.script, "TOPLEFT", V.help.frame, "BOTTOMLEFT", 0, -gap)
  also(V.script, "BOTTOMRIGHT", V.summary.frame, "TOPRIGHT", 0, gap)
end

local function layoutCompany(c, gap, row)
  put(V.companyTitle, "TOPLEFT", c, "TOPLEFT")
  also(V.companyTitle, "TOPRIGHT", c, "TOPRIGHT")
  put(V.companySub, "TOPLEFT", V.companyTitle.frame, "BOTTOMLEFT", 0, -gap / 2)
  also(V.companySub, "TOPRIGHT", V.companyTitle.frame, "BOTTOMRIGHT", 0, -gap / 2)
  V.companySub:fit()
  put(V.prompter, "BOTTOMLEFT", c, "BOTTOMLEFT")
  put(V.reoffer, "LEFT", V.prompter.frame, "RIGHT", gap, 0)
  put(V.keep, "LEFT", V.prompter.frame, "RIGHT", gap, 0)
  put(V.leave, "BOTTOMRIGHT", c, "BOTTOMRIGHT")
  put(V.company, "TOPLEFT", V.companySub.frame, "BOTTOMLEFT", 0, -gap)
  also(V.company, "BOTTOMRIGHT", c, "BOTTOMRIGHT", 0, row + gap)
end

local function layout()
  local f = V.frame
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  layoutHeader(f, pad, gap, row)
  local top = pad + row + gap
  fillBelowHeader(V.playsPage, f, top, pad)
  layoutLibrary(V.playsPage, gap)
  layoutEditor(V.playsPage, gap, row)
  fillBelowHeader(V.companyPage, f, top, pad)
  layoutCompany(V.companyPage, gap, row)
  fillBelowHeader(V.schedulePage, f, top, pad)
  ns.StageSchedule.layout()
end

local function paintTabs()
  V.tabPlays:setEnabled(page ~= "plays")
  V.tabCompany:setEnabled(page ~= "company")
  V.tabSchedule:setEnabled(page ~= "schedule")
  V.playsPage:SetShown(page == "plays")
  V.companyPage:SetShown(page == "company")
  V.schedulePage:SetShown(page == "schedule")
end

local function buildPlaysPage(f)
  local p = CreateFrame("Frame", nil, f)
  V.playsPage = p
  V.list = UI.List(p, { create = createPlayRow, render = renderPlayRow, onClick = function(play) choose(play.id) end,
    empty = L.STAGE_NO_PLAYS })
  V.newPlay = UI.Button(p, { kind = "plain", text = L.STAGE_NEW_PLAY, width = LIST_W, onClick = newPlay })
  V.example = UI.Button(p, { kind = "plain", text = L.STAGE_EXAMPLE, tooltip = L.STAGE_EXAMPLE_TIP, width = LIST_W,
    onClick = addExample })
  V.name = UI.Edit(p, { placeholder = L.STAGE_NAME_HINT, maxBytes = ns.Play.MAX_NAME,
    onChange = function() edited(false) end })
  V.help = UI.Label(p, { text = L.STAGE_FORMAT_HELP, font = "small", color = "muted", wrap = true })
  V.script = UI.TextArea(p, { lines = SCRIPT_LINES, onChange = function() edited(true) end })
  V.summary = UI.Label(p, { text = "", font = "small", color = "muted" })
  UI.Tooltip.attach(V.summary.frame, function() return V.summary.text ~= "" and V.summary.text or nil end)
  V.delete = UI.Button(p, { kind = "danger", text = L.DELETE, onClick = deletePlay })
  V.error = UI.Label(p, { text = "", font = "small", color = "danger" })
  UI.Tooltip.attach(V.error.frame, function() return V.error.text ~= "" and V.error.text or nil end)
  V.revert = UI.Button(p, { kind = "plain", text = L.STAGE_REVERT, onClick = revert })
  V.save = UI.Button(p, { kind = "primary", text = L.SAVE, onClick = save })
  V.accent = UI.Check(p, { label = L.STAGE_ACCENT, tooltip = L.STAGE_ACCENT_TIP,
    onChange = function(on) ns.Store.setSetting("stageAccent", on) end })
  V.tongue = UI.Check(p, { label = L.STAGE_TONGUE, tooltip = L.STAGE_TONGUE_TIP,
    onChange = function(on) ns.Store.setSetting("stageTongue", on) end })
  V.private = UI.Check(p, { label = L.STAGE_PRIVATE, tooltip = L.STAGE_PRIVATE_TIP,
    onChange = function(on) privateStage = on end })
  V.role = UI.Dropdown(p, { options = roleOptions, width = ROLE_W,
    onChange = function(value) rehearseRole = value ~= 0 and value or nil end })
  V.rehearse = UI.Button(p, { kind = "plain", text = L.STAGE_REHEARSE, tooltip = L.STAGE_REHEARSE_TIP,
    onClick = function() startOwn(function(play) return ns.Stage.rehearse(play.id, rehearseRole) end) end })
  V.direct = UI.Button(p, { kind = "primary", text = L.STAGE_DIRECT, tooltip = L.STAGE_DIRECT_TIP,
    onClick = function() startOwn(function(play) return ns.Stage.direct(play.id, { private = privateStage }) end) end })
end

local function keepCopy()
  local id, err = ns.Stage.keep()
  print(id and L("STAGE_KEPT", inert(ns.Store.play(id).name)) or err)
end

local function buildCompanyPage(f)
  local c = CreateFrame("Frame", nil, f)
  V.companyPage = c
  V.companyTitle = UI.Label(c, { text = "", font = "head" })
  V.companySub = UI.Label(c, { text = "", font = "small", color = "muted", wrap = true })
  V.company = UI.List(c, { create = createCompanyRow, render = renderCompanyRow, onClick = onCompanyClick, empty = "" })
  V.prompter = UI.Button(c, { kind = "primary", text = L.STAGE_OPEN_PROMPTER, onClick = function() ns.Prompter.show() end })
  V.reoffer = UI.Button(c, { kind = "plain", text = L.STAGE_REOFFER, tooltip = L.STAGE_REOFFER_TIP,
    onClick = function() ns.Stage.reoffer() end })
  V.keep = UI.Button(c, { kind = "plain", text = L.STAGE_KEEP, tooltip = L.STAGE_KEEP_TIP, onClick = keepCopy })
  V.leave = UI.Button(c, { kind = "danger", text = L.STAGE_LEAVE, onClick = function() StageView.leave() end })
end

function StageView.build(parent)
  local f = CreateFrame("Frame", nil, parent)
  V.frame = f
  V.heading = UI.Label(f, { text = L.STAGE_HEADING, font = "head", color = "accent" })
  V.tabPlays = UI.Button(f, { kind = "plain", text = L.STAGE_TAB_PLAYS, onClick = function() StageView.page("plays") end })
  V.tabCompany = UI.Button(f, { kind = "plain", text = L.STAGE_TAB_COMPANY, onClick = function() StageView.page("company") end })
  buildPlaysPage(f)
  V.tabSchedule = UI.Button(f, { kind = "plain", text = L.STAGE_TAB_SCHEDULE,
    onClick = function() StageView.page("schedule") end })
  buildCompanyPage(f)
  V.schedulePage = ns.StageSchedule.build(f)
  UI.restyle(layout)
  f:SetScript("OnSizeChanged", ns.Guard.wrap(layout, "StageView.size"))
  return f
end

function StageView.refresh()
  if not V.frame then return end
  paintTabs()
  if page == "plays" then
    V.list:setItems(playItems())
    paintPlays()
  elseif page == "company" then
    paintCompany()
  else
    ns.StageSchedule.refresh()
  end
end

local PAGES = { plays = true, company = true, schedule = true }

-- Show a page: "plays", "company" or "schedule".
function StageView.page(name)
  if not PAGES[name] then return end
  page = name
  StageView.refresh()
end

function StageView.show(arg)
  if PAGES[arg] then page = arg
  elseif ns.Stage.current() then page = "company" end
  if page == "plays" and not selectedId and not draft then
    local first = playItems()[1]
    selectedId = first and first.id or nil
  end
  StageView.refresh()
end

-- For tests: the page shown, the play chosen and whether an edit is waiting to be saved.
function StageView.state() return page, selectedId, draft ~= nil end
function StageView.select(id) choose(id) end
function StageView.companyRows()
  local out = {}
  for _, item in ipairs(companyItems()) do
    out[#out + 1] = { kind = item.kind, text = companyText(item), side = companySide(item), index = item.index }
  end
  return out
end

ns.Bus.on("stage.changed", function()
  if V.frame and V.frame:IsVisible() then StageView.refresh() end
end)

ns.Window.view("stage", { build = StageView.build, show = StageView.show, refresh = StageView.refresh })

ns.StageView = StageView
