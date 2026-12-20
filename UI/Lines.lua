local _, ns = ...

-- The Lines section of the scene page: the heading "Lines · N" with "+ Add" and "Paste many", a
-- row for each line (its switch, its text with variables as chips, at most three rows of it, its
-- emote; on hover the emote picker, move up, move down and delete), an editor that takes a row's
-- place when its text is clicked, the hints for a scene with no line or one, and under it all the
-- live preview: what the hovered or edited line (else the next in rotation) would say right now.
-- Row frames are made once and used again; the hover controls and the editor are one set each,
-- moved to the row they serve. Lua 5.1 only.
local Lines = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L
local P = ns.ScenePage

local MAX_BYTES = 255
local MAX_ROWS = 3            -- rows of text a line shows before it ends in an ellipsis
local ROW_PAD = 3
local PREVIEW_EVERY = 2       -- seconds between previews while the page is up
local PASTE_W, PASTE_LINES = 440, 10

local sceneId
local editing                 -- the id of the line in the editor, "new" for "+ Add", or nil
local hoverRow                -- the row the hover controls are on
local frame
local rows = {}
Lines.rows = rows

local function script(f, name, fn, label)
  f:SetScript(name, Guard.wrap(fn, label))
end

local function fontSize(object)
  local _, size = object:GetFont()
  return size or 12
end

local function scene() return sceneId and ns.Store.scene(sceneId) or nil end

local function findLine(id)
  local s = scene()
  if not s then return nil end
  for i, line in ipairs(s.lines) do
    if line.id == id then return line, i end
  end
  return nil
end

local function enabledCount(s)
  local n = 0
  for _, line in ipairs(s.lines) do if line.enabled ~= false then n = n + 1 end end
  return n
end

-- The text the editor would save: one line (the chat cannot carry a line break).
local function draft()
  return (Lines.editor.area:get():gsub("[\r\n]+", " "))
end

-- What the editor holds, worked out: leading !directives (conditions), then either fragment
-- groups (@lead/@speech/@close) or one plain line. frags is nil for a plain line.
local function parsedDraft()
  local conditions, body = ns.Speaker.parseDirectives(Lines.editor.area:get())
  local frags = ns.Speaker.parseFragments(body)
  return conditions, body, frags
end

-- The plain rendering of a composed draft: the first fragment of each group, as a reader sees it.
local function sampleOf(frags)
  return ns.Speaker.assemble({ fragments = frags, text = "" }, true)
end

-- The editor text for a saved line: its directives first, then its fragments or its plain text.
local function editorTextFor(line)
  local rows = {}
  local c = line.conditions
  if c then
    if c.minLevel then rows[#rows + 1] = "!level " .. c.minLevel end
    if c.combat then rows[#rows + 1] = "!combat " .. c.combat end
    if c.target then rows[#rows + 1] = "!target " .. c.target end
    if c.metBefore ~= nil then rows[#rows + 1] = "!met " .. tostring(c.metBefore) end
    if c.moodMin ~= nil then rows[#rows + 1] = "!moodmin " .. c.moodMin end
    if c.moodMax ~= nil then rows[#rows + 1] = "!moodmax " .. c.moodMax end
  end
  local frags = line.fragments
  if frags then
    for _, group in ipairs({ "lead", "speech", "close" }) do
      local pool = frags[group]
      if pool and #pool > 0 then
        rows[#rows + 1] = "@" .. group
        for _, frag in ipairs(pool) do rows[#rows + 1] = frag end
      end
    end
  else
    rows[#rows + 1] = line.text or ""
  end
  return table.concat(rows, "\n")
end

----------------------------------------------------------------------------------------------------
-- Preview
----------------------------------------------------------------------------------------------------

local function previewText()
  local s = scene()
  if not s or #s.lines == 0 then return nil end
  local line
  if hoverRow and hoverRow:IsShown() and hoverRow.lineId then
    line = findLine(hoverRow.lineId)
  elseif editing then
    local own = editing ~= "new" and findLine(editing) or nil
    local conditions, body, frags = parsedDraft()
    line = { text = body, fragments = frags, conditions = conditions, emote = own and own.emote or nil }
  end
  local text, emote = ns.Speaker.preview(s, {}, line)
  if text and text ~= "" and emote then return L("PREVIEW_SAYS_EMOTE", text, P.emoteText(emote)) end
  if text and text ~= "" then return L("PREVIEW_SAYS", text) end
  if emote then return L("PREVIEW_EMOTE_ONLY", P.emoteText(emote)) end
  return L.PREVIEW_NOTHING
end

-- Work the preview out again; the page is laid out again only when its height changed.
function Lines.updatePreview()
  if not (frame and frame:IsVisible()) then return end
  local label = Lines.preview
  local text = previewText()
  if not text then
    if label.frame:IsShown() then label.frame:Hide(); P.layout() end
    return
  end
  local before = label.frame:IsShown() and label.frame:GetHeight() or -1
  label:setText(text)
  label.frame:Show()
  if math.abs(label.frame:GetHeight() - before) > 0.01 then P.layout() end
end

----------------------------------------------------------------------------------------------------
-- Hover controls
----------------------------------------------------------------------------------------------------

local function unhover()
  local row = hoverRow
  hoverRow = nil
  Lines.hoverBar.frame:Hide()
  if row and row.emoteToken then row.emote:Show() end
end

-- Put the hover controls on row.
function Lines.hover(row)
  if not (row and row.lineId and row:IsShown()) then return end
  local B = Lines.hoverBar
  if hoverRow and hoverRow ~= row then unhover() end
  hoverRow = row
  local f = B.frame
  f:SetParent(row)
  f:SetFrameLevel(row:GetFrameLevel() + 5)
  f:ClearAllPoints()
  f:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
  local _, index = findLine(row.lineId)
  local s = scene()
  B.up:setEnabled(index ~= nil and index > 1)
  B.down:setEnabled(index ~= nil and s ~= nil and index < #s.lines)
  row.emote:Hide()
  f:Show()
  Lines.updatePreview()
end

-- The mouse left row, a part of it or one of the controls on it: unless it is still over the row
-- or the controls, they go. (Where the client has no IsMouseOver, they go.)
local function leave()
  local row = hoverRow
  if not row then return end
  if row.IsMouseOver and row:IsMouseOver() then return end
  local bar = Lines.hoverBar.frame
  if bar:IsShown() and bar.IsMouseOver and bar:IsMouseOver() then return end
  unhover()
  Lines.updatePreview()
end

-- A part of row that takes the mouse (its check, its text) counts as the row: the game sends the
-- row OnLeave when the mouse goes onto one, and the part OnEnter.
local function hoverWith(row, part)
  part:HookScript("OnEnter", Guard.wrap(function() Lines.hover(row) end, "Lines.partEnter"))
  part:HookScript("OnLeave", Guard.wrap(function() leave() end, "Lines.partLeave"))
end

local function hoveredLine()
  if not (hoverRow and hoverRow.lineId) then return nil end
  return findLine(hoverRow.lineId)
end

local function buildHoverBar()
  local B = {}
  Lines.hoverBar = B
  B.frame = CreateFrame("Frame", nil, frame)
  B.frame:Hide()
  B.emote = UI.IconButton(B.frame, { glyph = L.GLYPH_EMOTE, tooltip = L.LINE_EMOTE_TIP, onClick = function(b)
    local line = hoveredLine()
    if not line then return end
    local id, sid = line.id, sceneId
    ns.Pickers.emote(b.frame, line.emote, function(token)
      ns.Store.updateLine(sid, id, { emote = token or false })
    end, function()
      local s = ns.Store.scene(sid)
      for _, l in ipairs(s and s.lines or {}) do if l.id == id then return true end end
      return false
    end)
  end })
  B.up = UI.IconButton(B.frame, { glyph = L.GLYPH_UP, tooltip = L.LINE_UP_TIP, onClick = function()
    local line, index = hoveredLine()
    if line and index > 1 then ns.Store.moveLine(sceneId, line.id, index - 1) end
  end })
  B.down = UI.IconButton(B.frame, { glyph = L.GLYPH_DOWN, tooltip = L.LINE_DOWN_TIP, onClick = function()
    local line, index = hoveredLine()
    local s = scene()
    if line and s and index < #s.lines then ns.Store.moveLine(sceneId, line.id, index + 1) end
  end })
  B.delete = UI.IconButton(B.frame, { glyph = L.GLYPH_DELETE, color = "danger", tooltip = L.LINE_DELETE_TIP,
    onClick = function()
      local line = hoveredLine()
      if not line then return end
      local id, sid = line.id, sceneId
      P.lastConfirm = UI.Confirm(L("LINE_DELETE_Q", ns.Chips.display(line.text)), L.DELETE, function()
        ns.Store.deleteLine(sid, id)
      end)
    end })
  B.buttons = { B.emote, B.up, B.down, B.delete }
  for _, b in ipairs(B.buttons) do
    b.frame:HookScript("OnLeave", Guard.wrap(leave, "Lines.leave"))
  end
  UI.restyle(function()
    local row = Theme.metric("row")
    for i, b in ipairs(B.buttons) do
      b.frame:ClearAllPoints()
      b.frame:SetPoint("TOPLEFT", B.frame, "TOPLEFT", (i - 1) * row, 0)
    end
    B.frame:SetSize(#B.buttons * row, row)
  end)
end

----------------------------------------------------------------------------------------------------
-- Rows
----------------------------------------------------------------------------------------------------

local function newRow(i)
  local row = CreateFrame("Button", nil, frame)   -- takes the mouse for hovering; no click of its own
  row.stripe = row:CreateTexture(nil, "BACKGROUND")
  row.stripe:SetAllPoints(row)
  row.check = UI.Check(row, { tooltip = L.LINE_ENABLED_TIP, onChange = function(value)
    if row.lineId then ns.Store.updateLine(sceneId, row.lineId, { enabled = value }) end
  end })
  -- Only a click on the text opens the editor: the text sits on a button the size of it.
  row.hit = CreateFrame("Button", nil, row)
  row.hit:RegisterForClicks("LeftButtonUp")
  row.text = row.hit:CreateFontString(nil, "OVERLAY")
  row.text:SetJustifyH("LEFT")
  row.text:SetJustifyV("TOP")
  row.text:SetWordWrap(true)
  if row.text.SetNonSpaceWrap then row.text:SetNonSpaceWrap(true) end   -- a 255-byte word wraps too
  if row.text.SetMaxLines then row.text:SetMaxLines(MAX_ROWS) end
  row.emote = row:CreateFontString(nil, "OVERLAY")
  row.emote:SetWordWrap(false)
  row.emote:SetJustifyH("RIGHT")
  row.hit:SetAllPoints(row.text)
  script(row.hit, "OnClick", function() if row.lineId then Lines.edit(row.lineId) end end, "Lines.row")
  script(row, "OnEnter", function(r) Lines.hover(r) end, "Lines.enter")
  script(row, "OnLeave", function() leave() end, "Lines.rowLeave")
  hoverWith(row, row.check.frame)
  hoverWith(row, row.hit)
  rows[i] = row
  return row
end

-- How many rows of text the font string takes in its width, at most MAX_ROWS.
local function textRows(fs)
  local n
  if fs.GetNumLines then n = fs:GetNumLines() end
  if type(n) ~= "number" or n < 1 then
    local size = fontSize(fs)
    n = math.floor((fs:GetStringHeight() or size) / size + 0.5)
  end
  if n < 1 then n = 1 end
  if n > MAX_ROWS then n = MAX_ROWS end
  return n
end

-- Fill and place row for line (the index-th) in width; returns its height.
local function layoutRow(row, line, index, width, y)
  local gap, rowH = Theme.metric("gap"), Theme.metric("row")
  row.lineId = line.id
  row.check:set(line.enabled ~= false)
  UI.font(row.text, "body")
  UI.font(row.emote, "small")
  row.text:SetTextColor(Theme.color(line.enabled ~= false and "ink" or "muted"))
  row.emote:SetTextColor(Theme.color("muted"))
  if index % 2 == 1 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() else row.stripe:Hide() end

  local checkW = row.check.frame:GetWidth()
  local right = 4 * rowH
  local textW = math.max(1, width - checkW - gap - gap - right)
  local size = fontSize(row.text)
  local lineH = size + (row.text.GetSpacing and row.text:GetSpacing() or 0)
  local inset = math.max(0, (rowH - lineH) / 2)
  row.text:ClearAllPoints()
  row.text:SetPoint("TOPLEFT", row, "TOPLEFT", checkW + gap, -inset)
  row.text:SetWidth(textW)
  row.text:SetHeight(0)
  row.text:SetText(ns.Chips.display(line.text))
  -- A little slack: a font's rows can come out a pixel taller than its size and spacing, and a
  -- height cut to the sum would lose the third.
  local textH = textRows(row.text) * lineH + 2
  row.text:SetHeight(textH)   -- what runs over the last row ends in the client's ellipsis
  local h = math.max(rowH, textH + 2 * inset) + ROW_PAD

  row.check.frame:ClearAllPoints()
  row.check.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
  row.emoteToken = line.emote
  row.emote:SetText(line.emote and P.emoteText(line.emote) or "")
  row.emote:ClearAllPoints()
  row.emote:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -math.max(0, (rowH - fontSize(row.emote)) / 2))
  row.emote:SetWidth(right - 2)
  row.emote:SetShown(line.emote ~= nil and row ~= hoverRow)

  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
  row:SetSize(width, h)
  row:Show()
  return h
end

----------------------------------------------------------------------------------------------------
-- Editor
----------------------------------------------------------------------------------------------------

local function counterPaint()
  local E = Lines.editor
  local _, body, frags = parsedDraft()
  local used, ok
  if frags then
    local sample = sampleOf(frags)
    used, ok = #sample, sample ~= ""
  else
    local text = (body:gsub("[\r\n]+", " "))
    used, ok = #text, ns.Schema.trim(text) ~= ""
  end
  E.counter:SetText(L("BYTE_COUNT", used, MAX_BYTES))
  E.counter:SetTextColor(Theme.color(used > MAX_BYTES and "danger" or "muted"))
  E.save:setEnabled(used <= MAX_BYTES and ok)
end

local function closeEditor()
  editing = nil
  local E = Lines.editor
  if E.area.edit:HasFocus() then E.area.edit:ClearFocus() end
  E.frame:Hide()
end

function Lines.cancel()
  if not editing then return end
  closeEditor()
  P.layout()
  Lines.updatePreview()
end

function Lines.save()
  if not editing or not Lines.editor.save.enabled then return end
  local conditions, body, frags = parsedDraft()
  local text = frags and sampleOf(frags) or (body:gsub("[\r\n]+", " "):gsub("^%s*(.-)%s*$", "%1"))
  local what, sid = editing, sceneId
  closeEditor()   -- first: the Store's change draws the page again
  if what == "new" then
    ns.Store.addLine(sid, text, frags, conditions)
  else
    ns.Store.updateLine(sid, what, { text = text, fragments = frags or false, conditions = conditions or false })
  end
  P.layout()
end

-- Before the editor opens on another line: save the draft in it if it was changed (closing it
-- otherwise). A changed draft that cannot be saved (too long, or empty) is kept open instead, and
-- false returned, so nothing typed is lost.
local function commitDraft()
  if not editing then return true end
  local E = Lines.editor
  if E.area:get() == (E.loaded or "") then
    closeEditor()
    return true
  end
  if not E.save.enabled then
    E.area:focus()
    return false
  end
  Lines.save()
  return true
end

local function openEditor(what, text)
  local E = Lines.editor
  if hoverRow then unhover() end
  editing = what
  E.loaded = text or ""
  E.area:set(text or "")
  E.frame:Show()
  counterPaint()
  P.layout()
  E.area:focus()
  if E.frame.top then P.reveal(Lines.part, E.frame.top, E.frame:GetHeight()) end
  Lines.updatePreview()
end

-- Edit a line of the scene shown in place.
function Lines.edit(lineId)
  if editing == lineId then return end
  if not commitDraft() then return end
  local line = findLine(lineId)
  if not line then return end
  openEditor(lineId, editorTextFor(line))
end

-- Open an empty editor under the last line; Save adds it.
function Lines.add()
  if not scene() then return end
  if editing == "new" then Lines.editor.area:focus() return end
  if not commitDraft() then return end
  openEditor("new", "")
end

local function layoutEditor(width, y)
  local E = Lines.editor
  local gap, rowH = Theme.metric("gap"), Theme.metric("row")
  local f = E.frame
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
  E.area.width = width
  E.area.frame:ClearAllPoints()
  E.area.frame:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -ROW_PAD)
  E.area.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -ROW_PAD)
  E.area:paint()
  local areaH = E.area.frame:GetHeight()
  local by = ROW_PAD + areaH + gap
  UI.font(E.counter, "small")
  E.counter:ClearAllPoints()
  E.counter:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(by + (rowH - fontSize(E.counter)) / 2))
  local x = width
  for _, b in ipairs({ E.save, E.cancel, E.insert }) do
    local w = b.frame:GetWidth()
    x = x - w
    b.frame:ClearAllPoints()
    b.frame:SetPoint("TOPLEFT", f, "TOPLEFT", x, -by)
    x = x - gap
  end
  local h = by + rowH + ROW_PAD
  f:SetSize(width, h)
  f.top = y
  return h
end

local function buildEditor()
  local E = {}
  Lines.editor = E
  E.frame = CreateFrame("Frame", nil, frame)
  E.frame:Hide()
  E.area = UI.TextArea(E.frame, { lines = 3, onChange = function()
    counterPaint()
    Lines.updatePreview()
  end })
  UI.Tooltip.attach(E.area.frame, L.LINE_COMPOSE_TIP)
  -- Enter saves and Escape gives up, as in the game's own edit boxes; Shift+Enter starts a new row,
  -- for the @group and !directive rows of a composed line.
  script(E.area.edit, "OnEnterPressed", function()
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
      E.area:insert("\n")
    else
      Lines.save()
    end
  end, "Lines.enter")
  script(E.area.edit, "OnEscapePressed", function() Lines.cancel() end, "Lines.escape")
  E.counter = E.frame:CreateFontString(nil, "OVERLAY")
  E.counter:SetWordWrap(false)
  UI.font(E.counter, "small")
  E.insert = UI.Button(E.frame, { text = L.INSERT_VARIABLE, kind = "plain", onClick = function(b)
    ns.Chips.menu(b.frame, function(tok)
      E.area:insert(tok)
      E.area:focus()
    end)
  end })
  E.cancel = UI.Button(E.frame, { text = L.CANCEL, kind = "plain", onClick = function() Lines.cancel() end })
  E.save = UI.Button(E.frame, { text = L.SAVE, kind = "primary", tooltip = L.LINE_TOO_LONG_TIP,
    onClick = function() Lines.save() end })
end

----------------------------------------------------------------------------------------------------
-- Paste many
----------------------------------------------------------------------------------------------------

local function pasteCount()
  local n = 0
  for row in (Lines.paste.area:get() .. "\n"):gmatch("(.-)\r?\n") do
    if ns.Schema.trim(row) ~= "" then n = n + 1 end
  end
  return n
end

local function pastePaint()
  local Pm = Lines.paste
  local n = pasteCount()
  Pm.add:setText(n == 1 and L.PASTE_ADD_ONE or L("PASTE_ADD", n))
  Pm.add:setEnabled(n > 0)
end

function Lines.closePaste()
  local Pm = Lines.paste
  if Pm and Pm.frame:IsShown() then Pm.frame:Hide() end
end

local function layoutPaste()
  local Pm = Lines.paste
  local pad, gap, rowH = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local f = Pm.frame
  local win = ns.Window.frame
  local w = PASTE_W
  local room = win:GetWidth() - 2 * pad
  if room > 0 and w > room then w = room end
  local inner = w - 2 * pad
  Pm.title:setWidth(inner)
  Pm.title.frame:ClearAllPoints()
  Pm.title.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -pad)
  local y = pad + Pm.title.frame:GetHeight() + gap
  Pm.area.width = inner
  Pm.area.frame:ClearAllPoints()
  Pm.area.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  Pm.area.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
  Pm.area:paint()
  y = y + Pm.area.frame:GetHeight() + gap
  Pm.cancel.frame:ClearAllPoints()
  Pm.cancel.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
  Pm.add.frame:ClearAllPoints()
  Pm.add.frame:SetPoint("TOPRIGHT", Pm.cancel.frame, "TOPLEFT", -gap, 0)
  f:SetSize(w, y + rowH + pad)
  f:ClearAllPoints()
  f:SetPoint("CENTER", win, "CENTER", 0, 0)
end

local function buildPaste()
  local Pm = {}
  Lines.paste = Pm
  local panel = UI.Panel(ns.Window.frame, { kind = "popup" })
  Pm.panel, Pm.frame = panel, panel.frame
  local f = panel.frame
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:Hide()
  Pm.title = UI.Label(f, { text = L.PASTE_TITLE, wrap = true })
  Pm.area = UI.TextArea(f, { lines = PASTE_LINES, onChange = function() pastePaint() end })
  script(Pm.area.edit, "OnEscapePressed", function() Lines.closePaste() end, "Lines.pasteEscape")
  Pm.add = UI.Button(f, { kind = "primary", onClick = function()
    local text, sid = Pm.area:get(), sceneId
    Lines.closePaste()
    if sid then ns.Store.addLines(sid, text) end
  end })
  Pm.cancel = UI.Button(f, { text = L.CANCEL, kind = "plain", onClick = function() Lines.closePaste() end })
  UI.onEscape(f, function() Lines.closePaste() end)
  UI.restyle(layoutPaste)
end

----------------------------------------------------------------------------------------------------
-- Script (timed steps for the scene)
----------------------------------------------------------------------------------------------------

function Lines.closeScript()
  local Pm = Lines.scriptBox
  if Pm and Pm.frame:IsShown() then Pm.frame:Hide() end
end

local function layoutScript()
  local Pm = Lines.scriptBox
  local pad, gap, rowH = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local f = Pm.frame
  local win = ns.Window.frame
  local w = PASTE_W
  local room = win:GetWidth() - 2 * pad
  if room > 0 and w > room then w = room end
  local inner = w - 2 * pad
  Pm.title:setWidth(inner)
  Pm.title.frame:ClearAllPoints()
  Pm.title.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -pad)
  local y = pad + Pm.title.frame:GetHeight() + gap
  Pm.help:setWidth(inner)
  Pm.help.frame:ClearAllPoints()
  Pm.help.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  y = y + Pm.help.frame:GetHeight() + gap
  Pm.area.width = inner
  Pm.area.frame:ClearAllPoints()
  Pm.area.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  Pm.area.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
  Pm.area:paint()
  y = y + Pm.area.frame:GetHeight() + gap
  Pm.cancel.frame:ClearAllPoints()
  Pm.cancel.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
  Pm.clear.frame:ClearAllPoints()
  Pm.clear.frame:SetPoint("TOPRIGHT", Pm.cancel.frame, "TOPLEFT", -gap, 0)
  Pm.save.frame:ClearAllPoints()
  Pm.save.frame:SetPoint("TOPRIGHT", Pm.clear.frame, "TOPLEFT", -gap, 0)
  f:SetSize(w, y + rowH + pad)
  f:ClearAllPoints()
  f:SetPoint("CENTER", win, "CENTER", 0, 0)
end

local function buildScript()
  local Pm = {}
  Lines.scriptBox = Pm
  local panel = UI.Panel(ns.Window.frame, { kind = "popup" })
  Pm.panel, Pm.frame = panel, panel.frame
  local f = panel.frame
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:Hide()
  Pm.title = UI.Label(f, { text = L.SCRIPT_TITLE, wrap = true })
  Pm.help = UI.Label(f, { text = L.SCRIPT_HELP, color = "muted", wrap = true })
  Pm.area = UI.TextArea(f, { lines = 8 })
  script(Pm.area.edit, "OnEscapePressed", function() Lines.closeScript() end, "Lines.scriptEscape")
  Pm.save = UI.Button(f, { text = L.SAVE, kind = "primary", onClick = function()
    local text, sid = Pm.area:get(), sceneId
    Lines.closeScript()
    if sid then ns.Store.updateScene(sid, { script = ns.Speaker.parseScript(text) or false }) end
  end })
  Pm.clear = UI.Button(f, { text = L.SCRIPT_CLEAR, kind = "plain", onClick = function()
    local sid = sceneId
    Lines.closeScript()
    if sid then ns.Store.updateScene(sid, { script = false }) end
  end })
  Pm.cancel = UI.Button(f, { text = L.CANCEL, kind = "plain", onClick = function() Lines.closeScript() end })
  UI.onEscape(f, function() Lines.closeScript() end)
  UI.restyle(layoutScript)
end

-- Open the script box for the scene shown, filled with its steps as rows.
function Lines.openScript()
  local s = scene()
  if not s then return end
  if Lines.closePaste then Lines.closePaste() end   -- one box at a time
  if not Lines.scriptBox then buildScript() end
  local Pm = Lines.scriptBox
  Pm.area:set(ns.Speaker.scriptText(s.script))
  layoutScript()
  Pm.frame:Show()
  Pm.frame:Raise()
  Pm.area:focus()
end

-- Open the "Paste many" box: one new line for each row pasted that is not blank.
function Lines.openPaste()
  if not scene() then return end
  if Lines.closeScript then Lines.closeScript() end   -- one box at a time
  if not Lines.paste then buildPaste() end
  local Pm = Lines.paste
  Pm.area:set("")
  pastePaint()
  layoutPaste()
  Pm.frame:Show()
  Pm.frame:Raise()
  Pm.area:focus()
end

----------------------------------------------------------------------------------------------------
-- The section
----------------------------------------------------------------------------------------------------

-- The row showing the line with this id (it may be scrolled out of view), or nil.
function Lines.rowFor(lineId)
  for _, row in ipairs(rows) do
    if row:IsShown() and row.lineId == lineId then return row end
  end
  return nil
end

local function refresh(s, changed)
  if changed or s.id ~= sceneId then
    sceneId = s.id
    if editing then closeEditor() end
    if hoverRow then unhover() end
    Lines.closePaste()
    Lines.closeScript()
  elseif editing and editing ~= "new" and not findLine(editing) then
    closeEditor()   -- the line went away underneath
  end
end

local function layout(width)
  local s = scene()
  if not s then return 1 end
  local gap, rowH = Theme.metric("gap"), Theme.metric("row")
  -- The heading, and the two buttons at its right.
  Lines.heading:setText(L("LINES_HEADING", #s.lines))
  local pw, aw, sw = Lines.pasteButton.frame:GetWidth(), Lines.addButton.frame:GetWidth(), Lines.scriptButton.frame:GetWidth()
  Lines.pasteButton.frame:ClearAllPoints()
  Lines.pasteButton.frame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  Lines.addButton.frame:ClearAllPoints()
  Lines.addButton.frame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(pw + gap), 0)
  Lines.scriptButton.frame:ClearAllPoints()
  Lines.scriptButton.frame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(pw + aw + 2 * gap), 0)
  Lines.heading:setWidth(math.max(1, width - pw - aw - sw - 4 * gap))
  Lines.heading.frame:ClearAllPoints()
  Lines.heading.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -math.max(0, (rowH - Lines.heading.frame:GetHeight()) / 2))
  local y = rowH + gap

  local used = 0
  for i, line in ipairs(s.lines) do
    local row = rows[i] or newRow(i)
    if editing == line.id then
      row:Hide(); row.lineId = nil
      y = y + layoutEditor(width, y)
    else
      y = y + layoutRow(row, line, i, width, y)
    end
    used = i
  end
  for i = used + 1, #rows do rows[i]:Hide(); rows[i].lineId = nil end
  if hoverRow and not (hoverRow:IsShown() and hoverRow.lineId) then unhover() end
  if editing == "new" then y = y + layoutEditor(width, y) end
  y = y + gap

  local hint
  if #s.lines == 0 then hint = L.HINT_NO_LINES
  elseif enabledCount(s) == 1 then hint = L.HINT_ONE_LINE end
  if hint then
    Lines.hint:setWidth(width)
    Lines.hint:setText(hint)
    Lines.hint.frame:ClearAllPoints()
    Lines.hint.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
    Lines.hint.frame:Show()
    y = y + Lines.hint.frame:GetHeight() + gap
  else
    Lines.hint.frame:Hide()
  end

  local text = previewText()
  if text then
    Lines.preview:setWidth(width)
    Lines.preview:setText(text)
    Lines.preview.frame:ClearAllPoints()
    Lines.preview.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
    Lines.preview.frame:Show()
    y = y + Lines.preview.frame:GetHeight()
  else
    Lines.preview.frame:Hide()
  end

  if s.script and #s.script > 0 then
    Lines.scriptNote:setWidth(width)
    Lines.scriptNote:setText(L("SCRIPT_SUMMARY", #s.script))
    Lines.scriptNote.frame:ClearAllPoints()
    Lines.scriptNote.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
    Lines.scriptNote.frame:Show()
    y = y + Lines.scriptNote.frame:GetHeight()
  else
    Lines.scriptNote.frame:Hide()
  end
  return y
end

local function build(parent)
  frame = CreateFrame("Frame", nil, parent)
  Lines.frame = frame
  Lines.heading = UI.Label(frame, { font = "head", color = "accent" })
  Lines.addButton = UI.Button(frame, { text = L.ADD_LINE, kind = "plain", tooltip = L.ADD_LINE_TIP,
    onClick = function() Lines.add() end })
  Lines.pasteButton = UI.Button(frame, { text = L.PASTE_MANY, kind = "plain", tooltip = L.PASTE_MANY_TIP,
    onClick = function() Lines.openPaste() end })
  Lines.scriptButton = UI.Button(frame, { text = L.SCRIPT_BUTTON, kind = "plain", tooltip = L.SCRIPT_TIP,
    onClick = function() Lines.openScript() end })
  Lines.hint = UI.Label(frame, { color = "muted", wrap = true })
  Lines.hint.frame:Hide()
  Lines.preview = UI.Label(frame, { color = "muted", wrap = true })
  Lines.preview.frame:Hide()
  Lines.scriptNote = UI.Label(frame, { color = "muted", wrap = true })
  Lines.scriptNote.frame:Hide()
  buildHoverBar()
  buildEditor()
  -- While the page is up the preview is worked out again every few seconds and on a new target.
  local elapsed = 0
  script(frame, "OnUpdate", function(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed >= PREVIEW_EVERY then
      elapsed = 0
      Lines.updatePreview()
    end
  end, "Lines.tick")
  ns.Client.listen("PLAYER_TARGET_CHANGED", function() Lines.updatePreview() end)
  script(frame, "OnHide", function() Lines.closePaste() Lines.closeScript() end, "Lines.hide")
  Lines.part = { frame = frame, refresh = refresh, layout = layout }
  return Lines.part
end

P.section("lines", build)

ns.Lines = Lines
