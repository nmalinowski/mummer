local _, ns = ...

-- The Lines section of the scene page: the heading with "+ Add", "Paste many" and the script box,
-- a row for each line (its switch, its text with variables as chips, its emote; on hover the emote
-- picker, move up, move down and delete), an editor that takes a row's place when its text is
-- clicked, hints for a scene with no line or one, and the live preview: what the hovered or edited
-- line (else the next in rotation) would say right now. Row frames are made once and used again;
-- the hover controls and the editor are one set each, moved to the row they serve. Lua 5.1 only.
local Lines = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L
local Page = ns.ScenePage

local MAX_BYTES = 255
local MAX_ROWS = 3            -- rows of text a line shows before it ends in an ellipsis
local ROW_PAD = 3
local PREVIEW_EVERY = 2       -- seconds between previews while the page is up
local PASTE_W, PASTE_LINES = 440, 10   -- the paste and script boxes' width; rows the paste box shows
local SCRIPT_LINES = 8
local HOVER_BUTTONS = 4       -- emote, up, down, delete: the room a row keeps on its right for them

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

local function shownScene() return sceneId and ns.Store.scene(sceneId) or nil end

local function findLine(id)
  local scene = shownScene()
  if not scene then return nil end
  for i, line in ipairs(scene.lines) do
    if line.id == id then return line, i end
  end
  return nil
end

local function enabledCount(scene)
  local n = 0
  for _, line in ipairs(scene.lines) do if line.enabled ~= false then n = n + 1 end end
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
  local textRows = {}
  local conditions = line.conditions
  if conditions then
    if conditions.minLevel then textRows[#textRows + 1] = "!level " .. conditions.minLevel end
    if conditions.combat then textRows[#textRows + 1] = "!combat " .. conditions.combat end
    if conditions.target then textRows[#textRows + 1] = "!target " .. conditions.target end
    if conditions.metBefore ~= nil then textRows[#textRows + 1] = "!met " .. tostring(conditions.metBefore) end
    if conditions.moodMin ~= nil then textRows[#textRows + 1] = "!moodmin " .. conditions.moodMin end
    if conditions.moodMax ~= nil then textRows[#textRows + 1] = "!moodmax " .. conditions.moodMax end
  end
  local frags = line.fragments
  if frags then
    for _, group in ipairs({ "lead", "speech", "close" }) do
      local pool = frags[group]
      if pool and #pool > 0 then
        textRows[#textRows + 1] = "@" .. group
        for _, frag in ipairs(pool) do textRows[#textRows + 1] = frag end
      end
    end
  else
    textRows[#textRows + 1] = line.text or ""
  end
  return table.concat(textRows, "\n")
end

----------------------------------------------------------------------------------------------------
-- Preview
----------------------------------------------------------------------------------------------------

local function previewText()
  local scene = shownScene()
  if not scene or (#scene.lines == 0 and not editing and not (scene.script and #scene.script > 0)) then return nil end
  local line
  if hoverRow and hoverRow:IsShown() and hoverRow.lineId then
    line = findLine(hoverRow.lineId)
  elseif editing then
    local own = editing ~= "new" and findLine(editing) or nil
    local conditions, body, frags = parsedDraft()
    line = { text = body, fragments = frags, conditions = conditions, emote = own and own.emote or nil }
  end
  local text, emote = ns.Speaker.preview(scene, {}, line)
  if text and text ~= "" and emote then return L("PREVIEW_SAYS_EMOTE", text, Page.emoteText(emote)) end
  if text and text ~= "" then return L("PREVIEW_SAYS", text) end
  if emote then return L("PREVIEW_EMOTE_ONLY", Page.emoteText(emote)) end
  return L.PREVIEW_NOTHING
end

-- Work the preview out again; the page is laid out again only when its height changed.
function Lines.updatePreview()
  if not (frame and frame:IsVisible()) then return end
  local label = Lines.preview
  local text = previewText()
  if not text then
    if label.frame:IsShown() then label.frame:Hide(); Page.layout() end
    return
  end
  local before = label.frame:IsShown() and label.frame:GetHeight() or -1
  label:setText(text)
  label.frame:Show()
  if math.abs(label.frame:GetHeight() - before) > 0.01 then Page.layout() end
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
  local bar = Lines.hoverBar
  if hoverRow and hoverRow ~= row then unhover() end
  hoverRow = row
  local f = bar.frame
  f:SetParent(row)
  f:SetFrameLevel(row:GetFrameLevel() + 5)
  f:ClearAllPoints()
  f:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
  local _, index = findLine(row.lineId)
  local scene = shownScene()
  bar.up:setEnabled(index ~= nil and index > 1)
  bar.down:setEnabled(index ~= nil and scene ~= nil and index < #scene.lines)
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
  local bar = {}
  Lines.hoverBar = bar
  bar.frame = CreateFrame("Frame", nil, frame)
  bar.frame:Hide()
  bar.emote = UI.IconButton(bar.frame, { glyph = L.GLYPH_EMOTE, tooltip = L.LINE_EMOTE_TIP, onClick = function(button)
    local line = hoveredLine()
    if not line then return end
    local id, sid = line.id, sceneId
    ns.Pickers.emote(button.frame, line.emote, function(token)
      ns.Store.updateLine(sid, id, { emote = token or false })
    end, function()
      local scene = ns.Store.scene(sid)
      for _, saved in ipairs(scene and scene.lines or {}) do if saved.id == id then return true end end
      return false
    end)
  end })
  bar.up = UI.IconButton(bar.frame, { glyph = L.GLYPH_UP, tooltip = L.LINE_UP_TIP, onClick = function()
    local line, index = hoveredLine()
    if line and index > 1 then ns.Store.moveLine(sceneId, line.id, index - 1) end
  end })
  bar.down = UI.IconButton(bar.frame, { glyph = L.GLYPH_DOWN, tooltip = L.LINE_DOWN_TIP, onClick = function()
    local line, index = hoveredLine()
    local scene = shownScene()
    if line and scene and index < #scene.lines then ns.Store.moveLine(sceneId, line.id, index + 1) end
  end })
  bar.delete = UI.IconButton(bar.frame, { glyph = L.GLYPH_DELETE, color = "danger", tooltip = L.LINE_DELETE_TIP,
    onClick = function()
      local line = hoveredLine()
      if not line then return end
      local id, sid = line.id, sceneId
      Page.lastConfirm = UI.Confirm(L("LINE_DELETE_Q", ns.Chips.display(line.text)), L.DELETE, function()
        ns.Store.deleteLine(sid, id)
      end)
    end })
  bar.buttons = { bar.emote, bar.up, bar.down, bar.delete }
  for _, button in ipairs(bar.buttons) do
    button.frame:HookScript("OnLeave", Guard.wrap(leave, "Lines.leave"))
  end
  UI.restyle(function()
    local size = Theme.metric("row")
    for i, button in ipairs(bar.buttons) do
      button.frame:ClearAllPoints()
      button.frame:SetPoint("TOPLEFT", bar.frame, "TOPLEFT", (i - 1) * size, 0)
    end
    bar.frame:SetSize(#bar.buttons * size, size)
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
local function textRows(fontString)
  local count
  if fontString.GetNumLines then count = fontString:GetNumLines() end
  if type(count) ~= "number" or count < 1 then
    local size = fontSize(fontString)
    count = math.floor((fontString:GetStringHeight() or size) / size + 0.5)
  end
  if count < 1 then count = 1 end
  if count > MAX_ROWS then count = MAX_ROWS end
  return count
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
  local right = HOVER_BUTTONS * rowH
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
  local height = math.max(rowH, textH + 2 * inset) + ROW_PAD

  row.check.frame:ClearAllPoints()
  row.check.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
  row.emoteToken = line.emote
  row.emote:SetText(line.emote and Page.emoteText(line.emote) or "")
  row.emote:ClearAllPoints()
  row.emote:SetPoint("TOPRIGHT", row, "TOPRIGHT", -2, -math.max(0, (rowH - fontSize(row.emote)) / 2))
  row.emote:SetWidth(right - 2)
  row.emote:SetShown(line.emote ~= nil and row ~= hoverRow)

  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
  row:SetSize(width, height)
  row:Show()
  return height
end

----------------------------------------------------------------------------------------------------
-- Editor
----------------------------------------------------------------------------------------------------

local function counterPaint()
  local editor = Lines.editor
  local _, body, frags = parsedDraft()
  local used, ok
  if frags then
    local sample = sampleOf(frags)
    used, ok = #sample, sample ~= ""
  else
    local text = (body:gsub("[\r\n]+", " "))
    used, ok = #text, ns.Schema.trim(text) ~= ""
  end
  editor.counter:SetText(L("BYTE_COUNT", used, MAX_BYTES))
  editor.counter:SetTextColor(Theme.color(used > MAX_BYTES and "danger" or "muted"))
  editor.save:setEnabled(used <= MAX_BYTES and ok)
end

local function closeEditor()
  editing = nil
  local editor = Lines.editor
  if editor.area.edit:HasFocus() then editor.area.edit:ClearFocus() end
  editor.frame:Hide()
end

function Lines.cancel()
  if not editing then return end
  closeEditor()
  Page.layout()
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
  Page.layout()
end

-- Before the editor opens on another line: save the draft in it if it was changed (closing it
-- otherwise). A changed draft that cannot be saved (too long, or empty) is kept open instead, and
-- false returned, so nothing typed is lost.
local function commitDraft()
  if not editing then return true end
  local editor = Lines.editor
  if editor.area:get() == (editor.loaded or "") then
    closeEditor()
    return true
  end
  if not editor.save.enabled then
    editor.area:focus()
    return false
  end
  Lines.save()
  return true
end

local function openEditor(what, text)
  local editor = Lines.editor
  if hoverRow then unhover() end
  editing = what
  editor.loaded = text or ""
  editor.area:set(text or "")
  editor.frame:Show()
  counterPaint()
  if Page.segment and Page.segment() ~= "lines" then Page.showSegment("lines") end
  Page.layout()
  editor.area:focus()
  if editor.frame.top then Page.reveal(Lines.part, editor.frame.top, editor.frame:GetHeight()) end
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
  if not shownScene() then return end
  if editing == "new" then Lines.editor.area:focus() return end
  if not commitDraft() then return end
  openEditor("new", "")
end

local function layoutEditor(width, y)
  local editor = Lines.editor
  local gap, rowH = Theme.metric("gap"), Theme.metric("row")
  local f = editor.frame
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
  editor.area.width = width
  editor.area.frame:ClearAllPoints()
  editor.area.frame:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -ROW_PAD)
  editor.area.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -ROW_PAD)
  editor.area:paint()
  local areaH = editor.area.frame:GetHeight()
  local buttonsY = ROW_PAD + areaH + gap
  UI.font(editor.counter, "small")
  editor.counter:ClearAllPoints()
  editor.counter:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(buttonsY + (rowH - fontSize(editor.counter)) / 2))
  local x = width
  for _, button in ipairs({ editor.save, editor.cancel, editor.insert }) do   -- right to left
    x = x - button.frame:GetWidth()
    button.frame:ClearAllPoints()
    button.frame:SetPoint("TOPLEFT", f, "TOPLEFT", x, -buttonsY)
    x = x - gap
  end
  local height = buttonsY + rowH + ROW_PAD
  f:SetSize(width, height)
  f.top = y
  return height
end

local function buildEditor()
  local editor = {}
  Lines.editor = editor
  editor.frame = CreateFrame("Frame", nil, frame)
  editor.frame:Hide()
  editor.area = UI.TextArea(editor.frame, { lines = 3, onChange = function()
    counterPaint()
    Lines.updatePreview()
  end })
  UI.Tooltip.attach(editor.area.frame, L.LINE_COMPOSE_TIP)
  -- Enter saves and Escape gives up, as in the game's own edit boxes; Shift+Enter starts a new row,
  -- for the @group and !directive rows of a composed line.
  script(editor.area.edit, "OnEnterPressed", function()
    if type(IsShiftKeyDown) == "function" and IsShiftKeyDown() then
      editor.area:insert("\n")
    else
      Lines.save()
    end
  end, "Lines.enter")
  script(editor.area.edit, "OnEscapePressed", function() Lines.cancel() end, "Lines.escape")
  editor.counter = editor.frame:CreateFontString(nil, "OVERLAY")
  editor.counter:SetWordWrap(false)
  UI.font(editor.counter, "small")
  editor.insert = UI.Button(editor.frame, { text = L.INSERT_VARIABLE, kind = "plain", onClick = function(button)
    ns.Chips.menu(button.frame, function(token)
      editor.area:insert(token)
      editor.area:focus()
    end)
  end })
  editor.cancel = UI.Button(editor.frame, { text = L.CANCEL, kind = "plain", onClick = function() Lines.cancel() end })
  editor.save = UI.Button(editor.frame, { text = L.SAVE, kind = "primary", tooltip = L.LINE_TOO_LONG_TIP,
    onClick = function() Lines.save() end })
end

----------------------------------------------------------------------------------------------------
-- The paste and script boxes: popups over the window, one open at a time
----------------------------------------------------------------------------------------------------

-- A hidden popup box over the window, with its title.
local function newPopup(titleText, name)
  local box = {}
  local panel = UI.Panel(ns.Window.frame, { kind = "popup", name = name })
  box.panel, box.frame = panel, panel.frame
  local f = panel.frame
  f:SetFrameStrata("DIALOG")
  f:EnableMouse(true)
  f:Hide()
  box.title = UI.Label(f, { text = titleText, wrap = true })
  return box
end

-- Lay a box out centered on the window: labels (its title first) down the top, its text area under
-- them, and buttons (rightmost first) in a row under that.
local function layoutPopup(box, labels, buttons)
  local pad, gap, rowH = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local f = box.frame
  local win = ns.Window.frame
  local w = PASTE_W
  local room = win:GetWidth() - 2 * pad
  if room > 0 and w > room then w = room end
  local inner = w - 2 * pad
  local y = pad
  for _, label in ipairs(labels) do
    label:setWidth(inner)
    label.frame:ClearAllPoints()
    label.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
    y = y + label.frame:GetHeight() + gap
  end
  box.area.width = inner
  box.area.frame:ClearAllPoints()
  box.area.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  box.area.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
  box.area:paint()
  y = y + box.area.frame:GetHeight() + gap
  for i, button in ipairs(buttons) do
    button.frame:ClearAllPoints()
    if i == 1 then
      button.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
    else
      button.frame:SetPoint("TOPRIGHT", buttons[i - 1].frame, "TOPLEFT", -gap, 0)
    end
  end
  f:SetSize(w, y + rowH + pad)
  f:ClearAllPoints()
  f:SetPoint("CENTER", win, "CENTER", 0, 0)
end

-- How many lines "Paste many" would add: one for each row that is not blank.
local function pasteCount()
  local count = 0
  for row in (Lines.paste.area:get() .. "\n"):gmatch("(.-)\r?\n") do
    if ns.Schema.trim(row) ~= "" then count = count + 1 end
  end
  return count
end

local function pastePaint()
  local box = Lines.paste
  local count = pasteCount()
  box.add:setText(count == 1 and L.PASTE_ADD_ONE or L("PASTE_ADD", count))
  box.add:setEnabled(count > 0)
end

-- A box closed by something other than the player's choice (the window closing, another scene)
-- keeps what is in it for its scene, to come back when it next opens there.
local function keep(box, text)
  box.kept = sceneId and text ~= "" and { sceneId = sceneId, text = text } or nil
end

local function keptFor(box, id)
  local kept = box.kept
  return kept and kept.sceneId == id and kept.text or nil
end

-- discard: the box was answered (added, canceled), so nothing in it is kept.
function Lines.closePaste(discard)
  local box = Lines.paste
  if not (box and box.frame:IsShown()) then return end
  if discard then box.kept = nil else keep(box, box.area:get()) end
  box.frame:Hide()
end

local function layoutPaste()
  local box = Lines.paste
  layoutPopup(box, { box.title }, { box.cancel, box.add })
end

local function buildPaste()
  local box = newPopup(L.PASTE_TITLE, "MummerPasteBox")
  Lines.paste = box
  local f = box.frame
  box.area = UI.TextArea(f, { lines = PASTE_LINES, onChange = function() pastePaint() end })
  script(box.area.edit, "OnEscapePressed", function() Lines.closePaste(true) end, "Lines.pasteEscape")
  box.add = UI.Button(f, { kind = "primary", onClick = function()
    local text, sid = box.area:get(), sceneId
    Lines.closePaste(true)
    if sid then ns.Store.addLines(sid, text) end
  end })
  box.cancel = UI.Button(f, { text = L.CANCEL, kind = "plain", onClick = function() Lines.closePaste(true) end })
  UI.onEscape(f, function() Lines.closePaste(true) end)
  UI.escapePopup(f, function() Lines.closePaste(true) end)
  UI.restyle(layoutPaste)
end

-- The script box: the scene's timed steps, one to a row.
function Lines.closeScript(discard)
  local box = Lines.scriptBox
  if not (box and box.frame:IsShown()) then return end
  local scene = shownScene()
  local text = box.area:get()
  -- Only steps changed from the saved ones are worth keeping.
  if discard or not scene or text == ns.Speaker.scriptText(scene.script) then box.kept = nil else keep(box, text) end
  box.frame:Hide()
end

local function layoutScript()
  local box = Lines.scriptBox
  local labels = { box.title, box.help }
  if box.note.frame:IsShown() then labels[3] = box.note end
  layoutPopup(box, labels, { box.cancel, box.clear, box.save })
end

local function buildScript()
  local box = newPopup(L.SCRIPT_TITLE, "MummerScriptBox")
  Lines.scriptBox = box
  local f = box.frame
  box.help = UI.Label(f, { text = L.SCRIPT_HELP, color = "muted", wrap = true })
  -- Why a row of the saved script won't play; shown only then.
  box.note = UI.Label(f, { color = "danger", wrap = true })
  box.note.frame:Hide()
  box.area = UI.TextArea(f, { lines = SCRIPT_LINES })
  script(box.area.edit, "OnEscapePressed", function() Lines.closeScript(true) end, "Lines.scriptEscape")
  box.save = UI.Button(f, { text = L.SAVE, kind = "primary", onClick = function()
    local text, sid = box.area:get(), sceneId
    local steps, unplayable = ns.Speaker.parseScript(text)
    if not unplayable then Lines.closeScript(true) end
    if sid then ns.Store.updateScene(sid, { script = steps or false }) end
    if unplayable and box.frame:IsShown() then
      -- Saved as written, but the box stays open to say which row won't play.
      box.note:setText(L("SCRIPT_CHAT_ROW", unplayable[1]))
      box.note.frame:Show()
      layoutScript()
    end
  end })
  box.clear = UI.Button(f, { text = L.SCRIPT_CLEAR, kind = "plain", onClick = function()
    local sid = sceneId
    Lines.closeScript(true)
    if sid then ns.Store.updateScene(sid, { script = false }) end
  end })
  box.cancel = UI.Button(f, { text = L.CANCEL, kind = "plain", onClick = function() Lines.closeScript(true) end })
  UI.onEscape(f, function() Lines.closeScript(true) end)
  UI.escapePopup(f, function() Lines.closeScript(true) end)
  UI.restyle(layoutScript)
end

-- Open the script box for the scene shown, filled with its steps as rows.
function Lines.openScript()
  local scene = shownScene()
  if not scene then return end
  if Lines.closePaste then Lines.closePaste() end   -- one box at a time
  if not Lines.scriptBox then buildScript() end
  local box = Lines.scriptBox
  box.area:set(keptFor(box, scene.id) or ns.Speaker.scriptText(scene.script))
  box.note.frame:Hide()
  layoutScript()
  box.frame:Show()
  box.frame:Raise()
  box.area:focus()
end

-- Open the "Paste many" box: one new line for each row pasted that is not blank.
function Lines.openPaste()
  local scene = shownScene()
  if not scene then return end
  if Lines.closeScript then Lines.closeScript() end   -- one box at a time
  if not Lines.paste then buildPaste() end
  local box = Lines.paste
  box.area:set(keptFor(box, scene.id) or "")
  pastePaint()
  layoutPaste()
  box.frame:Show()
  box.frame:Raise()
  box.area:focus()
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

local function refresh(scene, changed)
  if changed or scene.id ~= sceneId then
    -- First, while sceneId still names the scene the boxes were opened for.
    Lines.closePaste()
    Lines.closeScript()
    sceneId = scene.id
    if editing then closeEditor() end
    if hoverRow then unhover() end
  elseif editing and editing ~= "new" and not findLine(editing) then
    closeEditor()   -- the line went away underneath
  end
end

-- Show label with text across width at y; returns its height.
local function placeNote(label, text, width, y)
  label:setWidth(width)
  label:setText(text)
  label.frame:ClearAllPoints()
  label.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
  label.frame:Show()
  return label.frame:GetHeight()
end

local function layout(width)
  local scene = shownScene()
  if not scene then return 1 end
  local gap, rowH = Theme.metric("gap"), Theme.metric("row")
  -- The heading, and the three buttons at its right.
  Lines.heading:setText(L("LINES_HEADING", #scene.lines))
  local pasteW, addW = Lines.pasteButton.frame:GetWidth(), Lines.addButton.frame:GetWidth()
  local scriptW = Lines.scriptButton.frame:GetWidth()
  Lines.pasteButton.frame:ClearAllPoints()
  Lines.pasteButton.frame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  Lines.addButton.frame:ClearAllPoints()
  Lines.addButton.frame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(pasteW + gap), 0)
  Lines.scriptButton.frame:ClearAllPoints()
  Lines.scriptButton.frame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(pasteW + addW + 2 * gap), 0)
  Lines.heading:setWidth(math.max(1, width - pasteW - addW - scriptW - 4 * gap))
  Lines.heading.frame:ClearAllPoints()
  Lines.heading.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -math.max(0, (rowH - Lines.heading.frame:GetHeight()) / 2))
  local y = rowH + gap

  local used = 0
  for i, line in ipairs(scene.lines) do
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
  if #scene.lines == 0 then hint = L.HINT_NO_LINES
  elseif enabledCount(scene) == 1 then hint = L.HINT_ONE_LINE end
  if hint then
    y = y + placeNote(Lines.hint, hint, width, y) + gap
  else
    Lines.hint.frame:Hide()
  end

  local text = previewText()
  if text then
    y = y + placeNote(Lines.preview, text, width, y)
  else
    Lines.preview.frame:Hide()
  end

  if scene.script and #scene.script > 0 then
    y = y + placeNote(Lines.scriptNote, L("SCRIPT_SUMMARY", #scene.script), width, y)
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
  script(frame, "OnHide", function()
    if hoverRow then unhover() end
    Lines.closePaste(); Lines.closeScript()
  end, "Lines.hide")
  Lines.part = { frame = frame, refresh = refresh, layout = layout }
  return Lines.part
end

Page.section("lines", build)

ns.Lines = Lines
