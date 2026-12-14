local _, ns = ...

-- /mum gallery: every widget in one window, in rows, for checking the look of each theme in the
-- game. Built on first open and kept. Lua 5.1 only.
local Gallery = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local LIST_ROWS = 200
local LIST_HEIGHT = 160
local PREVIEW_WIDTH = 240
local MIN_INNER = 560
local SAMPLE = "{target.name}"

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- Lay the parts of a row out left to right, centred in its height; returns the width they take.
local function flow(row, gap)
  local x, height = 0, 0
  for _, part in ipairs(row.parts) do
    local h = part.frame:GetHeight()
    if h > height then height = h end
  end
  for _, part in ipairs(row.parts) do
    local f = part.frame
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", row.frame, "TOPLEFT", x, -math.floor((height - f:GetHeight()) / 2 + 0.5))
    x = x + f:GetWidth() + gap
  end
  if x > 0 then x = x - gap end
  row.height = height
  return x
end

-- Place every row under the one before and size the window to the widest.
function Gallery.layout()
  local g = Gallery
  if not g.frame then return end
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  g.theme:set(Theme.setting())
  g.emoteButton:setText(L("GALLERY_EMOTE", g.emoteLabel or L.EMOTE_NONE))
  local inner = MIN_INNER
  for _, row in ipairs(g.rowDefs) do
    if row.parts then
      local w = flow(row, gap)
      if w > inner then inner = w end
    end
  end
  local y = pad
  for _, row in ipairs(g.rowDefs) do
    local f = row.frame
    if row.list then
      row.height = LIST_HEIGHT
    elseif row.divider then
      row.height = gap
    end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", g.frame, "TOPLEFT", pad, -y)
    f:SetSize(inner, row.height)
    y = y + row.height + gap
  end
  g.frame:SetSize(inner + 2 * pad, y - gap + pad)
end

local function addRow(parts, extra)
  local g = Gallery
  local row = extra or {}
  row.frame = CreateFrame("Frame", nil, g.frame)
  row.parts = parts
  g.rowDefs[#g.rowDefs + 1] = row
  g.rows[#g.rows + 1] = row.frame
  return row
end

local function themeOptions()
  local out = { { value = "auto", text = L.THEME_AUTO } }
  for _, t in ipairs(Theme.list()) do out[#out + 1] = { value = t.name, text = t.label } end
  return out
end

local function build()
  local g = Gallery
  g.rows, g.rowDefs = {}, {}
  local panel = UI.Panel(UIParent, { kind = "window" })
  g.panel, g.frame = panel, panel.frame
  local frame = g.frame
  frame:SetFrameStrata("HIGH")
  frame:SetToplevel(true)
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  script(frame, "OnDragStart", function(f) f:StartMoving() end, "Gallery.drag")
  script(frame, "OnDragStop", function(f) f:StopMovingOrSizing() end, "Gallery.drop")
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  frame:Hide()
  UI.onEscape(frame, Gallery.close)

  -- The title, the theme switch and the close button.
  local themeRow = addRow({})
  local title = UI.Label(themeRow.frame, { text = L.GALLERY_TITLE, font = "head" })
  local themeLabel = UI.Label(themeRow.frame, { text = L.GALLERY_THEME, color = "muted" })
  g.theme = UI.Dropdown(themeRow.frame, {
    value = Theme.setting(), options = themeOptions,
    onChange = function(value) Theme.use(value) end,
  })
  local close = UI.IconButton(themeRow.frame, { glyph = "x", tooltip = L.CLOSE, onClick = Gallery.close })
  themeRow.parts = { title, themeLabel, g.theme, close }

  -- Buttons of every kind.
  local buttonRow = addRow({})
  local p = buttonRow.frame
  local disabled = UI.Button(p, { text = L.GALLERY_DISABLED, tooltip = L.GALLERY_DISABLED_TIP })
  disabled:setEnabled(false)
  buttonRow.parts = {
    UI.Button(p, { text = L.GALLERY_PRIMARY, kind = "primary", tooltip = L.GALLERY_TIP }),
    UI.Button(p, { text = L.GALLERY_PLAIN, kind = "plain" }),
    UI.Button(p, { text = L.GALLERY_DANGER, kind = "danger" }),
    disabled,
    UI.IconButton(p, { glyph = "+", tooltip = L.GALLERY_TIP }),
  }

  -- Checks and a slider.
  local checkRow = addRow({})
  p = checkRow.frame
  local offCheck = UI.Check(p, { label = L.GALLERY_CHECK_OFF })
  offCheck:setEnabled(false)
  checkRow.parts = {
    UI.Check(p, { label = L.GALLERY_CHECK, value = true, tooltip = L.GALLERY_TIP }),
    offCheck,
    UI.Slider(p, { min = 0, max = 100, step = 5, value = 40, format = "%d%%" }),
  }

  -- Text boxes and a dropdown.
  local editRow = addRow({})
  p = editRow.frame
  editRow.parts = {
    UI.Edit(p, { placeholder = L.GALLERY_EDIT_HINT, maxBytes = 255 }),
    UI.Edit(p, { numeric = true, text = "30", width = 60 }),
    UI.Dropdown(p, { value = "SAY", options = {
      { "SAY", L.GALLERY_SAY }, { "YELL", L.GALLERY_YELL }, { "EMOTE", L.GALLERY_EMOTE_CHANNEL },
    } }),
  }

  -- A line with variables, and what it shows.
  local areaRow = addRow({})
  p = areaRow.frame
  g.textArea = UI.TextArea(p, { maxBytes = 255, lines = 3, onChange = function(text)
    g.preview:setText(ns.Chips.display(text))
    Gallery.layout()
  end })
  g.insertButton = UI.Button(p, { text = L.INSERT_VARIABLE, kind = "plain", onClick = function()
    ns.Chips.menu(g.insertButton.frame, function(token) g.textArea:insert(token) end)
  end })
  g.preview = UI.Label(p, { text = ns.Chips.display(L("GALLERY_SAMPLE", SAMPLE)), wrap = true, width = PREVIEW_WIDTH })
  areaRow.parts = { g.textArea, g.insertButton, g.preview }

  addRow(nil, { divider = true })
  local divider = UI.Divider(g.rowDefs[#g.rowDefs].frame)
  divider.frame:SetPoint("LEFT", g.rowDefs[#g.rowDefs].frame, "LEFT", 0, 0)
  divider.frame:SetPoint("RIGHT", g.rowDefs[#g.rowDefs].frame, "RIGHT", 0, 0)

  -- Popups: a menu, the pickers and a question.
  local popupRow = addRow({})
  p = popupRow.frame
  g.status = UI.Label(p, { text = "", color = "muted" })
  g.menuButton = UI.Button(p, { text = L.GALLERY_MENU, kind = "plain", onClick = function()
    UI.Menu.open(g.menuButton.frame, {
      { text = L.GALLERY_MENU_HEADER, header = true },
      { text = L.GALLERY_MENU_ITEM, onClick = function() g.status:setText(L.GALLERY_MENU_ITEM); Gallery.layout() end },
      { text = L.GALLERY_MENU_CHECKED, checked = true },
      { text = L.GALLERY_MENU_DISABLED, disabled = true },
      { divider = true },
      { text = L.GALLERY_MENU_SUB, submenu = {
        { text = L.GALLERY_MENU_ITEM, onClick = function() g.status:setText(L.GALLERY_MENU_ITEM); Gallery.layout() end },
      } },
    })
  end })
  g.emoteButton = UI.Button(p, { text = L("GALLERY_EMOTE", L.EMOTE_NONE), kind = "plain", onClick = function()
    ns.Pickers.emote(g.emoteButton.frame, g.emote, function(token)
      g.emote = token or nil
      g.emoteLabel = nil
      for _, e in ipairs(ns.Data.emotes()) do if e.token == token then g.emoteLabel = e.label end end
      Gallery.layout()
    end)
  end })
  g.sceneButton = UI.Button(p, { text = L.GALLERY_SCENE, kind = "plain", onClick = function()
    ns.Pickers.scene(g.sceneButton.frame, function(id)
      local scene = ns.Store.scene(id)
      g.status:setText(L("GALLERY_PICKED", scene and ns.ScenePage.inert(scene.name) or ""))
      Gallery.layout()
    end)
  end })
  local ask = UI.Button(p, { text = L.GALLERY_CONFIRM, kind = "danger", onClick = function()
    UI.Confirm(L.GALLERY_CONFIRM_TEXT, L.GALLERY_CONFIRM_YES, function()
      g.status:setText(L.GALLERY_CONFIRMED)
      Gallery.layout()
    end)
  end })
  popupRow.parts = { g.menuButton, g.emoteButton, g.sceneButton, ask, g.status }

  -- A long list.
  local listRow = addRow(nil, { list = true })
  g.list = UI.List(listRow.frame, {
    create = function(row)
      row.stripe = row:CreateTexture(nil, "BACKGROUND")
      row.stripe:SetAllPoints(row)
      row.text = row:CreateFontString(nil, "OVERLAY")
      row.text:SetWordWrap(false)
      row.text:SetJustifyH("LEFT")
      row.text:SetPoint("LEFT", row, "LEFT", 6, 0)
      row.text:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    end,
    render = function(row, _, index)
      UI.font(row.text, "body")
      row.text:SetTextColor(Theme.color("ink"))
      row.text:SetText(L("GALLERY_ROW", index))
      if index % 2 == 0 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() else row.stripe:Hide() end
    end,
  })
  g.list.frame:SetAllPoints(listRow.frame)
  local items = {}
  for i = 1, LIST_ROWS do items[i] = i end

  UI.restyle(Gallery.layout)   -- after every widget's own restyle, so their sizes are the new ones
  g.list:setItems(items)
end

function Gallery.open()
  if not Gallery.frame then build() end
  Gallery.layout()
  Gallery.frame:Show()
end

function Gallery.close()
  if Gallery.frame then Gallery.frame:Hide() end
end

function Gallery.toggle()
  if Gallery.frame and Gallery.frame:IsShown() then Gallery.close() else Gallery.open() end
end

ns.Bus.on("ui.gallery", Guard.wrap(Gallery.toggle, "Gallery"))

ns.Gallery = Gallery
