local _, ns = ...

-- The Tongue view: the active voice's tongue as a full builder. One list of word rules (whole
-- words and phrases, each replaced as written) with a search, rows edited in place, add, paste a
-- list or a !MUMT1: code, share and clear; a live preview below. Rules are saved as they are typed
-- and win over the scramble word list, which stays in Settings. The first real rule names the
-- tongue ("My tongue") if it has no name yet, so it can be switched on. Lua 5.1 only.
local TongueView = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local T = TongueView

local PREVIEW_MAX = 255
local ROW_BUTTON_W = { add = 96, paste = 92, share = 72, clear = 66 }
local FILTER_MIN_W = 90
local PASTE_LINES = 6
local FROM_BYTES, TO_BYTES = 40, 80   -- the longest word or phrase a rule replaces, and its replacement

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function activeVoice()
  if not ns.Store.ready() then return nil end
  return ns.Store.voice()
end

local function copyRules(rules)
  local out = {}
  for i, rule in ipairs(type(rules) == "table" and rules or {}) do out[i] = { from = rule.from or "", to = rule.to or "" } end
  return out
end

local function storedRules()
  local voice = activeVoice()
  return copyRules(voice and voice.tongueRules or {})
end

local function saveRules(rules)
  local voice = activeVoice()
  if not voice then return end
  ns.Store.updateVoice(voice.key, { tongueRules = rules })
end

-- The words a list already replaces, in lower case: a paste adds no second rule for one.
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

-- A tongue with rules but no name cannot speak: name it, so the use toggle has something to switch
-- on. The tongue itself is only switched on from the toggle, never by typing a rule.
local function namedFields(voice, fields)
  if voice.tongueName == "" then fields.tongueName = L.TONGUE_DEFAULT_NAME end
  return fields
end

----------------------------------------------------------------------------------------------------
-- The rule list
----------------------------------------------------------------------------------------------------

-- The rules showing that match the search, each with its place in the saved list.
local function buildItems(rules)
  local needle = (T.filterText or ""):lower()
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
  -- Say when a from can never fire, rather than let the rule sit there doing nothing. Set before
  -- saving: the save refreshes the view, and the hint is drawn from the notice then.
  if rule.from ~= "" and not ns.Tongue.matchable(rule.from) then
    T.notice = L.TONGUE_RULE_BAD
  elseif T.notice == L.TONGUE_RULE_BAD then
    T.notice = nil
  end
  local fields = { tongueRules = rules }
  if rule.from ~= "" or rule.to ~= "" then namedFields(voice, fields) end
  ns.Store.updateVoice(voice.key, fields)
end

-- Let go of the keyboard focus in every rule box. A change that moves rules about (a removal, an
-- add, a paste, another voice) hands the rows other rules, and a box that kept the focus would
-- type into whichever rule its row now holds.
local function dropFocus()
  if not T.list then return end
  for _, row in ipairs(T.list.rows) do
    if row.from and row.from.edit:HasFocus() then row.from.edit:ClearFocus() end
    if row.to and row.to.edit:HasFocus() then row.to.edit:ClearFocus() end
  end
end

local function deleteIndex(index)
  dropFocus()
  T.notice = nil
  local rules = storedRules()
  table.remove(rules, index)
  saveRules(rules)
  if T.rebuild then T.rebuild() end
end

local function createRow(row)
  row.from = UI.Edit(row, { width = 120, maxBytes = FROM_BYTES, placeholder = L.TONGUE_FROM,
    onChange = function() saveRow(row) end })
  row.to = UI.Edit(row, { width = 120, maxBytes = TO_BYTES, placeholder = L.TONGUE_TO,
    onChange = function() saveRow(row) end })
  row.del = UI.IconButton(row, { glyph = L.GLYPH_DELETE, color = "muted", tooltip = L.TONGUE_REMOVE,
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

function T.updatePreview()
  if not T.previewOut then return end
  local sample = T.previewIn:get()
  if sample == "" then sample = L.TONGUE_PREVIEW_SAMPLE end
  local voice = activeVoice()
  local before = T.previewOut.frame:GetHeight()
  T.previewOut:setText(voice and ns.Tongue.scrambleText(sample, voice) or sample)
  -- The output is anchored by its bottom and grows upward: when it rewraps taller or shorter the
  -- rows above it move, so the page is laid out again (as the scene page's preview does).
  if T.layout and math.abs(T.previewOut.frame:GetHeight() - before) > 0.01 then T.layout() end
end

function T.addRule()
  dropFocus()
  local rules = storedRules()
  if #rules >= ns.Schema.MAX_RULES then
    T.notice = L("DIALECT_FULL", ns.Schema.MAX_RULES)
    T.rebuild()
    return
  end
  T.notice = nil
  if T.filterText ~= "" then
    T.filterText = ""
    if T.filter then T.filter:set("") end
  end
  rules[#rules + 1] = { from = "", to = "" }
  saveRules(rules)
  if #T.list.items > 0 then T.list:scrollTo(#T.list.items) end
  for _, row in ipairs(T.list.rows) do
    if row.item and row.item.index == #rules and row.from then row.from:focus() return end
  end
end

function T.clear()
  local rules = storedRules()
  if #rules == 0 then return end
  UI.Confirm(L("TONGUE_CLEAR_CONFIRM", #rules), L.TONGUE_CLEAR, function()
    dropFocus()
    T.notice = nil
    saveRules({})
    T.rebuild()
  end)
end

function T.setUse(on)
  local voice = activeVoice()
  if not voice then return end
  local fields = { tongueOn = on == true }
  if fields.tongueOn and voice.tongueName == "" then fields.tongueName = L.TONGUE_DEFAULT_NAME end
  ns.Store.updateVoice(voice.key, fields)
end

----------------------------------------------------------------------------------------------------
-- Paste a list or a code
----------------------------------------------------------------------------------------------------

local function openPaste()
  if not T.paste then return end
  T.paste.area:set("")
  T.paste.frame:Show()
  T.layout()
  T.paste.area:focus()
end

local function closePaste()
  if not T.paste then return end
  T.paste.frame:Hide()
  T.layout()
end

local function applyPaste()
  local text = T.paste.area:get()
  if ns.ShareCode.isTongue(text) then
    local read = ns.ShareCode.readTongue(text)
    local voice = activeVoice()
    if read and voice then
      dropFocus()
      if T.name and T.name.edit:HasFocus() then T.name.edit:ClearFocus() end
      T.filterText = ""
      if T.filter then T.filter:set("") end
      T.notice = nil
      ns.Store.updateVoice(voice.key, {
        tongueName = read.name, tongueWords = read.words, tongueRules = read.rules,
      })
    else
      T.notice = L.DIALECT_SHARE_BAD
      T.rebuild()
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
  T.notice = full and L("DIALECT_FULL", ns.Schema.MAX_RULES) or nil
  if #rules > before then
    local voice = activeVoice()
    dropFocus()
    if T.name and T.name.edit:HasFocus() then T.name.edit:ClearFocus() end
    if voice then
      ns.Store.updateVoice(voice.key, namedFields(voice, { tongueRules = rules }))
    end
  else
    T.rebuild()
  end
  closePaste()
end

local function togglePaste()
  if T.paste.frame:IsShown() then closePaste() else openPaste() end
end

local function openShare()
  local voice = activeVoice()
  if not voice then return end
  local code, err = ns.ShareCode.tongueCode(voice.tongueName, voice.tongueWords, voice.tongueRules)
  if not code then T.notice = err; T.rebuild(); return end
  if T.notice then T.notice = nil; T.rebuild() end
  T.paste.area:set(code)
  T.paste.frame:Show()
  T.layout()
  T.paste.area:focus()
  if T.paste.area.edit.HighlightText then T.paste.area.edit:HighlightText() end
end

----------------------------------------------------------------------------------------------------
-- Building and drawing
----------------------------------------------------------------------------------------------------

function T.rebuild()
  if not T.list then return end
  T.hint:setText(T.notice or L.TONGUE_RULES_TIP)
  local voice = activeVoice()
  local rules = voice and voice.tongueRules or {}
  T.list.emptyText = L.TONGUE_EMPTY
  if #rules > 0 then T.list.emptyText = L.RULE_NO_MATCH end
  T.list.emptyLabel:setText(T.list.emptyText)
  T.list:setItems(buildItems(rules))
  T.updatePreview()
  if T.layout then T.layout() end
end

local function refresh()
  if not T.frame then return end
  local voice = activeVoice()
  if not voice then return end
  -- Another voice brings other rules into the same rows.
  if voice.key ~= T.shownVoice then
    dropFocus()
    if T.name.edit:HasFocus() then T.name.edit:ClearFocus() end
    T.paste.frame:Hide()
    T.paste.area:set("")
    T.filter.edit:ClearFocus()
    T.filter:set("")
    T.shownVoice, T.notice, T.filterText = voice.key, nil, ""
  end
  if not T.name.edit:HasFocus() then T.name:set(voice.tongueName or "") end
  T.use:set(voice.tongueOn == true)
  T.rebuild()
end

function T.layout()
  if not T.frame then return end
  local f = T.frame
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local width = f:GetWidth()
  if not width or width <= 0 then return end

  T.heading.frame:ClearAllPoints()
  T.heading.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -pad)
  T.use.frame:ClearAllPoints()
  T.use.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -pad)

  local y = pad + row + gap
  T.name.width = math.min(220, math.max(120, width - 2 * pad))
  T.name:paint()
  T.name.frame:ClearAllPoints()
  T.name.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)

  y = y + row + gap
  local buttonsW = 0
  local placed = { { T.clearButton, ROW_BUTTON_W.clear }, { T.shareButton, ROW_BUTTON_W.share },
                   { T.pasteButton, ROW_BUTTON_W.paste }, { T.addButton, ROW_BUTTON_W.add } }
  for _, entry in ipairs(placed) do buttonsW = buttonsW + entry[2] + gap end
  -- Beside the buttons the filter would be squeezed under its minimum and the leftmost button
  -- would land on top of it, stealing its clicks: at narrow widths the filter gets its own row.
  local beside = width - 2 * pad - buttonsW >= FILTER_MIN_W
  if not beside then
    T.filter.width = math.max(FILTER_MIN_W, width - 2 * pad)
    T.filter:paint()
    T.filter.frame:ClearAllPoints()
    T.filter.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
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
    T.filter.width = width - 2 * pad - buttonsW
    T.filter:paint()
    T.filter.frame:ClearAllPoints()
    T.filter.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  end

  y = y + row + gap
  T.hint:setWidth(math.max(1, width - 2 * pad))
  T.hint.frame:ClearAllPoints()
  T.hint.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  y = y + T.hint.frame:GetHeight() + gap

  if T.paste.frame:IsShown() then
    local paste = T.paste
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
  T.previewOut:setWidth(math.max(1, width - 2 * pad))
  T.previewOut.frame:ClearAllPoints()
  T.previewOut.frame:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", pad, bottom)
  local outH = T.previewOut.frame:GetHeight()
  if not outH or outH <= 0 then outH = row end
  T.previewCaption:setWidth(math.max(1, width - 2 * pad))
  local captionH = T.previewCaption.frame:GetHeight()
  if not captionH or captionH <= 0 then captionH = row end
  T.previewIn.width = math.min(420, math.max(120, width - 2 * pad))
  T.previewIn:paint()
  T.previewIn.frame:ClearAllPoints()
  T.previewIn.frame:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", pad, bottom + outH + gap)
  T.previewCaption.frame:ClearAllPoints()
  T.previewCaption.frame:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", pad, bottom + outH + gap + row + gap)

  T.list.frame:ClearAllPoints()
  T.list.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  T.list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, bottom + outH + gap + row + gap + captionH + gap)
end

function T.build(parent)
  local f = CreateFrame("Frame", nil, parent)
  T.frame = f
  T.filterText = ""
  T.heading = UI.Label(f, { text = L.TONGUE_HEADING, font = "head", color = "accent" })
  T.use = UI.Check(f, { label = L.TONGUE_USE, tooltip = L.TONGUE_USE_TIP,
    onChange = function(value) T.setUse(value) end })
  T.name = UI.Edit(f, { width = 200, maxBytes = 32, placeholder = L.TONGUE_NAME_PLACEHOLDER,
    onChange = function(text)
      local voice = activeVoice()
      if voice then ns.Store.updateVoice(voice.key, { tongueName = text }) end
    end })
  UI.Tooltip.attach(T.name.frame, L.SETTINGS_TONGUE_NAME_TIP)
  T.filter = UI.Edit(f, { width = 160, placeholder = L.TONGUE_FILTER,
    onChange = function(text) T.filterText = text or ""; T.rebuild() end })
  T.addButton = UI.Button(f, { text = L.TONGUE_ADD_SHORT, kind = "plain",
    onClick = function() T.addRule() end })
  T.pasteButton = UI.Button(f, { text = L.TONGUE_PASTE, kind = "plain", tooltip = L.TONGUE_PASTE_TIP,
    onClick = togglePaste })
  T.shareButton = UI.Button(f, { text = L.TONGUE_SHARE, kind = "plain", tooltip = L.TONGUE_SHARE_TIP,
    onClick = openShare })
  T.clearButton = UI.Button(f, { text = L.TONGUE_CLEAR, kind = "plain", tooltip = L.TONGUE_CLEAR_TIP,
    onClick = function() T.clear() end })
  T.hint = UI.Label(f, { color = "muted", wrap = true })
  T.list = UI.List(f, { rowHeight = Theme.metric("row"), create = createRow, render = renderRow })
  T.previewCaption = UI.Label(f, { text = L.TONGUE_PREVIEW, wrap = true })
  T.previewIn = UI.Edit(f, { width = 300, maxBytes = PREVIEW_MAX, placeholder = L.TONGUE_PREVIEW_SAMPLE,
    onChange = function() T.updatePreview() end })
  UI.Tooltip.attach(T.previewIn.frame, L.TONGUE_PREVIEW_TIP)
  T.previewOut = UI.Label(f, { color = "muted", wrap = true })

  T.paste = {}
  T.paste.frame = CreateFrame("Frame", nil, f)
  T.paste.frame:Hide()
  T.paste.hint = UI.Label(T.paste.frame, { text = L.TONGUE_PASTE_HINT, color = "muted", wrap = true })
  T.paste.area = UI.TextArea(T.paste.frame, { lines = PASTE_LINES })
  T.paste.add = UI.Button(T.paste.frame, { text = L.DIALECT_PASTE_ADD, kind = "primary",
    onClick = applyPaste })
  T.paste.cancel = UI.Button(T.paste.frame, { text = L.CANCEL, kind = "plain", onClick = closePaste })
  script(T.paste.area.edit, "OnEscapePressed", closePaste, "Tongue.pasteEscape")

  -- A theme pass lays the page out again. Guarded, so a layout problem can never abort the build
  -- and leave a blank page: the widgets stay put and the next size/layout pass tries again.
  UI.restyle(Guard.wrap(function() if T.frame then T.layout() end end, "Tongue.restyle"))
  script(f, "OnSizeChanged", function() T.layout() end, "Tongue.size")
  script(f, "OnHide", function()
    dropFocus()
    if T.paste and T.paste.frame:IsShown() then T.paste.frame:Hide(); T.paste.area:set("") end
  end, "Tongue.hide")
  return f
end

function T.show()
  refresh()
  -- The window may size the page after it is brought in front; lay it out once more when it has.
  ns.Client.after(0, function()
    if T.frame and T.frame:IsShown() then T.layout() end
  end)
end

ns.Window.view("tongue", { build = T.build, show = T.show, refresh = refresh })
ns.TongueView = T
