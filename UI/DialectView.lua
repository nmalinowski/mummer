local _, ns = ...

-- The Dialect view: the active voice's own dialect as a full dictionary. Two lists (whole words and
-- phrases, and letter sounds) with a search, rows edited in place, add, paste a list, copy a
-- built-in dialect whole, and clear; a live preview below. Rules are saved as they are typed. The
-- first real rule names the dialect ("My dialect") and picks it if no dialect is chosen, so it
-- appears in the Speech dialect list beside the built-ins. Lua 5.1 only.
local DialectView = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local D = DialectView

local PREVIEW_MAX = 255
local ROW_BUTTON_W = { add = 96, paste = 92, share = 72, copy = 150, clear = 66 }
local FILTER_MIN_W = 90
local PASTE_LINES = 6
local FROM_BYTES, TO_BYTES = 40, 80   -- the longest word or sound a rule replaces, and its replacement

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function activeVoice()
  if not ns.Store.ready() then return nil end
  return ns.Store.voice()
end

local function keyFor(tab) return tab == "words" and "dialectWords" or "dialectSounds" end
local function kindFor(tab) return tab == "words" and L.DIALECT_KIND_WORDS or L.DIALECT_KIND_SOUNDS end

local function copyRules(rules)
  local out = {}
  for i, rule in ipairs(type(rules) == "table" and rules or {}) do out[i] = { from = rule.from or "", to = rule.to or "" } end
  return out
end

local function storedRules()
  local voice = activeVoice()
  return copyRules(voice and voice[keyFor(D.tab)] or {})
end

local function saveRules(rules)
  local voice = activeVoice()
  if not voice then return end
  ns.Store.updateVoice(voice.key, { [keyFor(D.tab)] = rules })
end

-- The words a list already replaces, in lower case: a copy or a paste adds no second rule for one.
local function fromSet(rules)
  local set = {}
  for _, rule in ipairs(rules) do
    local from = (rule.from or ""):lower()
    if from ~= "" then set[from] = true end
  end
  return set
end

-- Add a rule unless the list replaces its word already. Returns false when the list is full.
local function addNew(rules, seen, from, to)
  local key = from:lower()
  if seen[key] then return true end
  if #rules >= ns.Schema.MAX_RULES then return false end
  rules[#rules + 1] = { from = from, to = to }
  seen[key] = true
  return true
end

-- Building something makes the dialect usable and visible: name it, and choose it if nothing is.
local function namedFields(voice, fields)
  if voice.dialectCustomName == "" then fields.dialectCustomName = L.SETTINGS_DIALECT_DEFAULT_NAME end
  if voice.dialect == "none" then fields.dialect = "custom" end
  return fields
end

----------------------------------------------------------------------------------------------------
-- The rule list
----------------------------------------------------------------------------------------------------

-- The rules of the list showing that match the search, each with its place in the saved list.
local function buildItems(rules)
  local needle = (D.filterText or ""):lower()
  local items = {}
  for i, rule in ipairs(rules) do
    if needle == "" or (rule.from or ""):lower():find(needle, 1, true)
        or (rule.to or ""):lower():find(needle, 1, true) then
      items[#items + 1] = { index = i, from = rule.from, to = rule.to }
    end
  end
  return items
end

local function saveRow(row)
  local item = row.item
  if not item then return end
  local voice = activeVoice()
  if not voice then return end
  local rules = storedRules()
  local rule = rules[item.index]
  if not rule then return end
  rule.from, rule.to = row.from:get(), row.to:get()
  local fields = { [keyFor(D.tab)] = rules }
  if rule.from ~= "" or rule.to ~= "" then namedFields(voice, fields) end
  ns.Store.updateVoice(voice.key, fields)
end

-- Let go of the keyboard focus in every rule box. A change that moves rules about (a removal, an
-- add, a copy, another list or voice) hands the rows other rules, and a box that kept the focus
-- would type into whichever rule its row now holds.
local function dropFocus()
  if not D.list then return end
  for _, row in ipairs(D.list.rows) do
    if row.from and row.from.edit:HasFocus() then row.from.edit:ClearFocus() end
    if row.to and row.to.edit:HasFocus() then row.to.edit:ClearFocus() end
  end
end

local function deleteIndex(index)
  dropFocus()
  D.notice = nil
  local rules = storedRules()
  table.remove(rules, index)
  saveRules(rules)
  if D.rebuild then D.rebuild() end
end

local function createRow(row)
  row.from = UI.Edit(row, { width = 120, maxBytes = FROM_BYTES, placeholder = L.SETTINGS_DIALECT_FROM,
    onChange = function() saveRow(row) end })
  row.to = UI.Edit(row, { width = 120, maxBytes = TO_BYTES, placeholder = L.SETTINGS_DIALECT_TO,
    onChange = function() saveRow(row) end })
  row.del = UI.IconButton(row, { glyph = L.GLYPH_DELETE, color = "muted", tooltip = L.SETTINGS_DIALECT_REMOVE,
    onClick = function() if row.item then deleteIndex(row.item.index) end end })
end

local function renderRow(row, item)
  -- Rows are reused as the list scrolls or narrows: if a row that had keyboard focus is handed a
  -- different rule, let the focus go rather than typing into the wrong one. The list has already
  -- set row.item, so the rule the row showed last is kept apart.
  if row.shownIndex ~= item.index then
    if row.from.edit:HasFocus() then row.from.edit:ClearFocus() end
    if row.to.edit:HasFocus() then row.to.edit:ClearFocus() end
  end
  row.shownIndex = item.index
  local width = row:GetWidth()
  local gap = Theme.metric("gap")
  local fieldW = math.max(40, math.floor((width - Theme.metric("row") - 2 * gap) / 2))
  if not row.from.edit:HasFocus() then row.from:set(item.from or "") end
  if not row.to.edit:HasFocus() then row.to:set(item.to or "") end
  row.from.width, row.to.width = fieldW, fieldW
  row.from:paint(); row.to:paint()
  row.from.frame:ClearAllPoints()
  row.from.frame:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
  row.to.frame:ClearAllPoints()
  row.to.frame:SetPoint("TOPLEFT", row, "TOPLEFT", fieldW + gap, 0)
  row.del.frame:ClearAllPoints()
  row.del.frame:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)
end

----------------------------------------------------------------------------------------------------
-- Actions
----------------------------------------------------------------------------------------------------

function D.updatePreview()
  if not D.previewOut then return end
  local sample = D.previewIn:get()
  if sample == "" then sample = L.SETTINGS_DIALECT_PREVIEW_SAMPLE end
  local voice = activeVoice()
  local before = D.previewOut.frame:GetHeight()
  D.previewOut:setText(ns.Dialect.apply(sample, "custom", "", 100, voice and voice.dialectWords or {}, voice and voice.dialectSounds or {}))
  -- The output is anchored by its bottom and grows upward: when it rewraps taller or shorter the
  -- rows above it move, so the page is laid out again (as the scene page's preview does).
  if D.layout and math.abs(D.previewOut.frame:GetHeight() - before) > 0.01 then D.layout() end
end

function D.addRule()
  dropFocus()
  local rules = storedRules()
  if #rules >= ns.Schema.MAX_RULES then
    D.notice = L("DIALECT_FULL", ns.Schema.MAX_RULES)
    D.rebuild()
    return
  end
  D.notice = nil
  if D.filterText ~= "" then
    D.filterText = ""
    if D.filter then D.filter:set("") end
  end
  rules[#rules + 1] = { from = "", to = "" }
  saveRules(rules)
  if #D.list.items > 0 then D.list:scrollTo(#D.list.items) end
  for _, row in ipairs(D.list.rows) do
    if row.item and row.item.index == #rules and row.from then row.from:focus() return end
  end
end

function D.switch(tab)
  if D.tab == tab then return end
  dropFocus()
  D.tab, D.notice = tab, nil
  D.filterText = ""
  if D.filter then D.filter:set("") end
  D.rebuild()
end

-- A built-in is copied whole, its words and its letter sounds, whichever list is showing.
function D.copyFrom(name)
  if type(name) ~= "string" or name == "" then return end
  local voice = activeVoice()
  if not voice then return end
  dropFocus()
  local words, sounds = ns.Dialect.rules(name)
  local fields, full = {}, false
  for key, source in pairs({ dialectWords = words, dialectSounds = sounds }) do
    local rules = copyRules(voice[key])
    local seen = fromSet(rules)
    for _, rule in ipairs(source) do
      if not addNew(rules, seen, rule.from, rule.to) then full = true break end
    end
    fields[key] = rules
  end
  D.notice = full and L("DIALECT_FULL", ns.Schema.MAX_RULES) or nil
  if #fields.dialectWords > 0 or #fields.dialectSounds > 0 then namedFields(voice, fields) end
  ns.Store.updateVoice(voice.key, fields)
end

function D.copyMenu()
  local items = {}
  for _, entry in ipairs(ns.Dialect.list(nil)) do
    if entry.name ~= "none" and entry.name ~= "custom" then
      local name = entry.name
      items[#items + 1] = { text = entry.label, onClick = function() D.copyFrom(name) end }
    end
  end
  local anchor = D.copyButton and D.copyButton.frame or D.frame
  if ns.UI.Menu then ns.UI.Menu.open(anchor, items) end
end

function D.clear()
  local rules = storedRules()
  if #rules == 0 then return end
  UI.Confirm(L("DIALECT_CLEAR_CONFIRM", #rules, kindFor(D.tab)), L.DIALECT_CLEAR, function()
    dropFocus()
    D.notice = nil
    saveRules({})
    D.rebuild()
  end)
end

function D.setUse(on)
  local voice = activeVoice()
  if not voice then return end
  if on then
    local fields = { dialect = "custom" }
    if voice.dialectCustomName == "" then fields.dialectCustomName = L.SETTINGS_DIALECT_DEFAULT_NAME end
    ns.Store.updateVoice(voice.key, fields)
  elseif voice.dialect == "custom" then
    ns.Store.updateVoice(voice.key, { dialect = "none" })
  end
end

----------------------------------------------------------------------------------------------------
-- Paste a list
----------------------------------------------------------------------------------------------------

local function openPaste()
  if not D.paste then return end
  D.paste.area:set("")
  D.paste.frame:Show()
  D.layout()
  D.paste.area:focus()
end

local function closePaste()
  if not D.paste then return end
  D.paste.frame:Hide()
  D.layout()
end

local function applyPaste()
  local text = D.paste.area:get()
  if ns.ShareCode.isDialect(text) then
    local read = ns.ShareCode.readDialect(text)
    local voice = activeVoice()
    if read and voice then
      dropFocus()
      if D.name and D.name.edit:HasFocus() then D.name.edit:ClearFocus() end
      D.filterText = ""
      if D.filter then D.filter:set("") end
      D.notice = nil
      ns.Store.updateVoice(voice.key, {
        dialectWords = read.words, dialectSounds = read.sounds,
        dialectCustomName = read.name, dialect = "custom",
      })
    else
      D.notice = L.DIALECT_SHARE_BAD
      D.rebuild()
    end
    closePaste()
    return
  end
  local rules = storedRules()
  local before, seen, full = #rules, fromSet(rules), false
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    local from, to = line:match("^%s*(.-)%s*=%s*(.-)%s*$")
    if not from then from, to = line:match("^%s*(.-)%s*\t%s*(.-)%s*$") end
    if from and from ~= "" and to and to ~= "" and not addNew(rules, seen, from, to) then
      full = true
      break
    end
  end
  D.notice = full and L("DIALECT_FULL", ns.Schema.MAX_RULES) or nil
  if #rules > before then
    local voice = activeVoice()
    dropFocus()
    if D.name and D.name.edit:HasFocus() then D.name.edit:ClearFocus() end
    if voice then
      ns.Store.updateVoice(voice.key, namedFields(voice, { [keyFor(D.tab)] = rules }))
    end
  else
    D.rebuild()
  end
  closePaste()
end

local function togglePaste()
  if D.paste.frame:IsShown() then closePaste() else openPaste() end
end

local function openShare()
  local voice = activeVoice()
  if not voice then return end
  local code = ns.ShareCode.dialectCode(voice)
  if not code then D.notice = L.SHARE_TOO_BIG; D.rebuild(); return end
  if D.notice then D.notice = nil; D.rebuild() end
  D.paste.area:set(code)
  D.paste.frame:Show()
  D.layout()
  D.paste.area:focus()
  if D.paste.area.edit.HighlightText then D.paste.area.edit:HighlightText() end
end

----------------------------------------------------------------------------------------------------
-- Building and drawing
----------------------------------------------------------------------------------------------------

function D.rebuild()
  if not D.list then return end
  local voice = activeVoice()
  local wordCount = #((voice and voice.dialectWords) or {})
  local soundCount = #((voice and voice.dialectSounds) or {})
  D.wordsTab.text = L("DIALECT_WORDS_TAB", wordCount)
  D.soundsTab.text = L("DIALECT_SOUNDS_TAB", soundCount)
  D.wordsTab.kind = D.tab == "words" and "primary" or "plain"
  D.soundsTab.kind = D.tab == "sounds" and "primary" or "plain"
  D.wordsTab:paint(); D.soundsTab:paint()
  D.addButton.text = D.tab == "words" and L.DIALECT_ADD_WORD_SHORT or L.DIALECT_ADD_SOUND_SHORT
  D.addButton:paint()
  D.hint:setText(D.notice or (D.tab == "words" and L.SETTINGS_DIALECT_WORDS_TIP or L.SETTINGS_DIALECT_SOUNDS_TIP))
  local rules = voice and voice[keyFor(D.tab)] or {}
  D.list.emptyText = D.tab == "words" and L.DIALECT_EMPTY_WORDS or L.DIALECT_EMPTY_SOUNDS
  if #rules > 0 then D.list.emptyText = L.RULE_NO_MATCH end
  D.list.emptyLabel:setText(D.list.emptyText)
  D.list:setItems(buildItems(rules))
  D.updatePreview()
  if D.layout then D.layout() end
end

local function refresh()
  if not D.frame then return end
  local voice = activeVoice()
  if not voice then return end
  -- Another voice brings other rules into the same rows.
  if voice.key ~= D.shownVoice then
    dropFocus()
    if D.name.edit:HasFocus() then D.name.edit:ClearFocus() end
    D.paste.frame:Hide()
    D.paste.area:set("")
    D.filter.edit:ClearFocus()
    D.filter:set("")
    D.shownVoice, D.notice, D.filterText = voice.key, nil, ""
  end
  if not D.name.edit:HasFocus() then D.name:set(voice.dialectCustomName or "") end
  D.use:set(voice.dialect == "custom")
  D.rebuild()
end

function D.layout()
  if not D.frame then return end
  local f = D.frame
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local width = f:GetWidth()
  if not width or width <= 0 then return end

  D.heading.frame:ClearAllPoints()
  D.heading.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -pad)
  D.use.frame:ClearAllPoints()
  D.use.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -pad)

  local y = pad + row + gap
  D.name.width = math.min(220, math.max(120, width - 2 * pad))
  D.name:paint()
  D.name.frame:ClearAllPoints()
  D.name.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  D.soundsTab.frame:ClearAllPoints()
  D.soundsTab.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
  D.wordsTab.frame:ClearAllPoints()
  D.wordsTab.frame:SetPoint("TOPRIGHT", D.soundsTab.frame, "TOPLEFT", -gap, 0)

  y = y + row + gap
  local buttonsW = 0
  local placed = { { D.clearButton, ROW_BUTTON_W.clear }, { D.copyButton, ROW_BUTTON_W.copy },
                   { D.shareButton, ROW_BUTTON_W.share }, { D.pasteButton, ROW_BUTTON_W.paste },
                   { D.addButton, ROW_BUTTON_W.add } }
  for _, entry in ipairs(placed) do buttonsW = buttonsW + entry[2] + gap end
  -- Beside the buttons the filter would be squeezed under its minimum and the leftmost button
  -- would land on top of it, stealing its clicks: at narrow widths the filter gets its own row.
  local beside = width - 2 * pad - buttonsW >= FILTER_MIN_W
  if not beside then
    D.filter.width = math.max(FILTER_MIN_W, width - 2 * pad)
    D.filter:paint()
    D.filter.frame:ClearAllPoints()
    D.filter.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
    y = y + row + gap
  end
  local right = -pad
  for _, entry in ipairs(placed) do
    local widget, w = entry[1], entry[2]
    widget.width = w
    widget:paint()
    widget.frame:ClearAllPoints()
    widget.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", right, -y)
    right = right - w - gap
  end
  if beside then
    D.filter.width = width - 2 * pad - buttonsW
    D.filter:paint()
    D.filter.frame:ClearAllPoints()
    D.filter.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  end

  y = y + row + gap
  D.hint:setWidth(math.max(1, width - 2 * pad))
  D.hint.frame:ClearAllPoints()
  D.hint.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  y = y + D.hint.frame:GetHeight() + gap

  if D.paste.frame:IsShown() then
    local paste = D.paste
    paste.hint:setWidth(math.max(1, width - 2 * pad))
    paste.hint.frame:ClearAllPoints()
    paste.hint.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
    y = y + paste.hint.frame:GetHeight() + gap
    paste.area.width = math.max(120, width - 2 * pad)
    paste.area:paint()
    paste.area.frame:ClearAllPoints()
    paste.area.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
    y = y + paste.area.frame:GetHeight() + gap
    paste.cancel.frame:ClearAllPoints()
    paste.cancel.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
    paste.add.frame:ClearAllPoints()
    paste.add.frame:SetPoint("TOPRIGHT", paste.cancel.frame, "TOPLEFT", -gap, 0)
    y = y + row + gap
  end

  local bottom = pad
  D.previewOut:setWidth(math.max(1, width - 2 * pad))
  D.previewOut.frame:ClearAllPoints()
  D.previewOut.frame:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", pad, bottom)
  local outH = D.previewOut.frame:GetHeight()
  if not outH or outH <= 0 then outH = row end
  D.previewCaption:setWidth(math.max(1, width - 2 * pad))
  local captionH = D.previewCaption.frame:GetHeight()
  if not captionH or captionH <= 0 then captionH = row end
  D.previewIn.width = math.min(420, math.max(120, width - 2 * pad))
  D.previewIn:paint()
  D.previewIn.frame:ClearAllPoints()
  D.previewIn.frame:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", pad, bottom + outH + gap)
  D.previewCaption.frame:ClearAllPoints()
  D.previewCaption.frame:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", pad, bottom + outH + gap + row + gap)

  D.list.frame:ClearAllPoints()
  D.list.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  D.list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, bottom + outH + gap + row + gap + captionH + gap)
end

function D.build(parent)
  local f = CreateFrame("Frame", nil, parent)
  D.frame = f
  D.tab, D.filterText = "words", ""
  D.heading = UI.Label(f, { text = L.DIALECT_HEADING, font = "head", color = "accent" })
  D.use = UI.Check(f, { label = L.DIALECT_USE, tooltip = L.DIALECT_USE_TIP,
    onChange = function(value) D.setUse(value) end })
  D.name = UI.Edit(f, { width = 200, maxBytes = 32, placeholder = L.SETTINGS_DIALECT_CUSTOM_NAME,
    onChange = function(text)
      local voice = activeVoice()
      if voice then ns.Store.updateVoice(voice.key, { dialectCustomName = text }) end
    end })
  UI.Tooltip.attach(D.name.frame, L.SETTINGS_DIALECT_CUSTOM_NAME_TIP)
  D.wordsTab = UI.Button(f, { text = "", width = 96, onClick = function() D.switch("words") end })
  D.soundsTab = UI.Button(f, { text = "", width = 110, kind = "plain", onClick = function() D.switch("sounds") end })
  D.filter = UI.Edit(f, { width = 160, placeholder = L.DIALECT_FILTER,
    onChange = function(text) D.filterText = text or ""; D.rebuild() end })
  D.addButton = UI.Button(f, { text = L.DIALECT_ADD_WORD_SHORT, kind = "plain",
    onClick = function() D.addRule() end })
  D.pasteButton = UI.Button(f, { text = L.DIALECT_PASTE, kind = "plain", tooltip = L.DIALECT_PASTE_TIP,
    onClick = togglePaste })
  D.shareButton = UI.Button(f, { text = L.DIALECT_SHARE, kind = "plain", tooltip = L.DIALECT_SHARE_TIP,
    onClick = openShare })
  D.copyButton = UI.Button(f, { text = L.DIALECT_COPY, kind = "plain", tooltip = L.DIALECT_COPY_TIP,
    onClick = function() D.copyMenu() end })
  D.clearButton = UI.Button(f, { text = L.DIALECT_CLEAR, kind = "plain", tooltip = L.DIALECT_CLEAR_TIP,
    onClick = function() D.clear() end })
  D.hint = UI.Label(f, { color = "muted", wrap = true })
  D.list = UI.List(f, { rowHeight = Theme.metric("row"), create = createRow, render = renderRow })
  D.previewCaption = UI.Label(f, { text = L.SETTINGS_DIALECT_PREVIEW, wrap = true })
  D.previewIn = UI.Edit(f, { width = 300, maxBytes = PREVIEW_MAX, placeholder = L.SETTINGS_DIALECT_PREVIEW_SAMPLE,
    onChange = function() D.updatePreview() end })
  UI.Tooltip.attach(D.previewIn.frame, L.SETTINGS_DIALECT_PREVIEW_TIP)
  D.previewOut = UI.Label(f, { color = "muted", wrap = true })

  D.paste = {}
  D.paste.frame = CreateFrame("Frame", nil, f)
  D.paste.frame:Hide()
  D.paste.hint = UI.Label(D.paste.frame, { text = L.DIALECT_PASTE_HINT, color = "muted", wrap = true })
  D.paste.area = UI.TextArea(D.paste.frame, { lines = PASTE_LINES })
  D.paste.add = UI.Button(D.paste.frame, { text = L.DIALECT_PASTE_ADD, kind = "primary",
    onClick = applyPaste })
  D.paste.cancel = UI.Button(D.paste.frame, { text = L.CANCEL, kind = "plain", onClick = closePaste })
  script(D.paste.area.edit, "OnEscapePressed", closePaste, "Dialect.pasteEscape")

  -- A theme pass lays the page out again. Guarded, so a layout problem can never abort the build
  -- and leave a blank page: the widgets stay put and the next size/layout pass tries again.
  UI.restyle(Guard.wrap(function() if D.frame then D.layout() end end, "Dialect.restyle"))
  script(f, "OnSizeChanged", function() D.layout() end, "Dialect.size")
  script(f, "OnHide", function()
    dropFocus()
    if D.paste and D.paste.frame:IsShown() then D.paste.frame:Hide(); D.paste.area:set("") end
  end, "Dialect.hide")
  return f
end

function D.show()
  D.tab = D.tab or "words"
  refresh()
  -- The window may size the page after it is brought in front; lay it out once more when it has.
  ns.Client.after(0, function()
    if D.frame and D.frame:IsShown() then D.layout() end
  end)
end

ns.Window.view("dialect", { build = D.build, show = D.show, refresh = refresh })
ns.DialectView = D
