local _, ns = ...

-- /mum gallery: every widget in one window, in rows, for checking the look of each theme in the
-- game. Built on first open and kept.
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
local ROW_TEXT_INSET = 6

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- Lay the parts of a row out left to right, centered in its height; returns the width they take.
local function flow(row, gap)
  local x, height = 0, 0
  for _, part in ipairs(row.parts) do
    local partHeight = part.frame:GetHeight()
    if partHeight > height then height = partHeight end
  end
  for _, part in ipairs(row.parts) do
    local frame = part.frame
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", row.frame, "TOPLEFT", x, -math.floor((height - frame:GetHeight()) / 2 + 0.5))
    x = x + frame:GetWidth() + gap
  end
  if x > 0 then x = x - gap end
  row.height = height
  return x
end

-- Place every row under the one before and size the window to the widest.
function Gallery.layout()
  if not Gallery.frame then return end
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  Gallery.theme:set(Theme.setting())
  Gallery.emoteButton:setText(L("GALLERY_EMOTE", Gallery.emoteLabel or L.EMOTE_NONE))
  if Gallery.preview and Gallery.textArea then
    local text = Gallery.textArea:get()
    Gallery.preview:setText(ns.Chips.display(text ~= "" and text or L("GALLERY_SAMPLE", SAMPLE)))
  end
  local inner = MIN_INNER
  for _, row in ipairs(Gallery.rowDefs) do
    if row.parts then
      local rowWidth = flow(row, gap)
      if rowWidth > inner then inner = rowWidth end
    end
  end
  local y = pad
  for _, row in ipairs(Gallery.rowDefs) do
    local frame = row.frame
    if row.list then
      row.height = LIST_HEIGHT
    elseif row.divider then
      row.height = gap
    end
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", Gallery.frame, "TOPLEFT", pad, -y)
    frame:SetSize(inner, row.height)
    y = y + row.height + gap
  end
  Gallery.frame:SetSize(inner + 2 * pad, y - gap + pad)
end

local function addRow(parts, extra)
  local row = extra or {}
  row.frame = CreateFrame("Frame", nil, Gallery.frame)
  row.parts = parts
  Gallery.rowDefs[#Gallery.rowDefs + 1] = row
  Gallery.rows[#Gallery.rows + 1] = row.frame
  return row
end

local function themeOptions()
  local out = { { value = "auto", text = L.THEME_AUTO } }
  for _, theme in ipairs(Theme.list()) do out[#out + 1] = { value = theme.name, text = theme.label } end
  return out
end

-- Show text in the popup row's status label.
local function showStatus(text)
  Gallery.status:setText(text)
  Gallery.layout()
end

local function build()
  Gallery.rows, Gallery.rowDefs = {}, {}
  local panel = UI.Panel(UIParent, { kind = "window" })
  Gallery.panel, Gallery.frame = panel, panel.frame
  local frame = Gallery.frame
  frame:SetFrameStrata("HIGH")
  frame:SetToplevel(true)
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:RegisterForDrag("LeftButton")
  script(frame, "OnDragStart", function(dragged) dragged:StartMoving() end, "Gallery.drag")
  script(frame, "OnDragStop", function(dragged) dragged:StopMovingOrSizing() end, "Gallery.drop")
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  frame:Hide()
  UI.onEscape(frame, Gallery.close)

  -- The title, the theme switch and the close button.
  local themeRow = addRow({})
  local title = UI.Label(themeRow.frame, { text = L.GALLERY_TITLE, font = "head" })
  local themeLabel = UI.Label(themeRow.frame, { text = L.GALLERY_THEME, color = "muted" })
  Gallery.theme = UI.Dropdown(themeRow.frame, {
    value = Theme.setting(), options = themeOptions,
    onChange = function(value) Theme.use(value) end,
  })
  local close = UI.IconButton(themeRow.frame, { glyph = L.GLYPH_CLOSE, tooltip = L.CLOSE, onClick = Gallery.close })
  themeRow.parts = { title, themeLabel, Gallery.theme, close }

  -- Buttons of every kind.
  local buttonRow = addRow({})
  local parent = buttonRow.frame
  local disabled = UI.Button(parent, { text = L.GALLERY_DISABLED, tooltip = L.GALLERY_DISABLED_TIP })
  disabled:setEnabled(false)
  buttonRow.parts = {
    UI.Button(parent, { text = L.GALLERY_PRIMARY, kind = "primary", tooltip = L.GALLERY_TIP }),
    UI.Button(parent, { text = L.GALLERY_PLAIN, kind = "plain" }),
    UI.Button(parent, { text = L.GALLERY_DANGER, kind = "danger" }),
    disabled,
    UI.IconButton(parent, { glyph = L.GLYPH_ADD, tooltip = L.GALLERY_TIP }),
  }

  -- Checks and a slider.
  local checkRow = addRow({})
  parent = checkRow.frame
  local offCheck = UI.Check(parent, { label = L.GALLERY_CHECK_OFF })
  offCheck:setEnabled(false)
  checkRow.parts = {
    UI.Check(parent, { label = L.GALLERY_CHECK, value = true, tooltip = L.GALLERY_TIP }),
    offCheck,
    UI.Slider(parent, { min = 0, max = 100, step = 5, value = 40, format = "%d%%" }),
  }

  -- The redesign widgets: toggles in their states, and a slider with no value box.
  local toggleRow = addRow({})
  parent = toggleRow.frame
  local offToggle = UI.Toggle(parent, { label = L.GALLERY_CHECK_OFF })
  local disabledToggle = UI.Toggle(parent, { label = L.GALLERY_DISABLED, value = true, tooltip = L.GALLERY_DISABLED_TIP })
  disabledToggle:setEnabled(false)
  toggleRow.parts = {
    UI.Toggle(parent, { label = L.GALLERY_CHECK, value = true, tooltip = L.GALLERY_TIP }),
    offToggle,
    disabledToggle,
    UI.Slider(parent, { min = 0.6, max = 1.5, step = 0.1, value = 1, format = "%.1f", valueBox = false }),
  }

  -- A segmented pill and selector cards: one card chosen, one idle, one disabled.
  local cardRow = addRow({})
  parent = cardRow.frame
  local segmented = UI.Segmented(parent, { value = "YELL", options = {
    { "SAY", L.GALLERY_SAY }, { "YELL", L.GALLERY_YELL }, { "EMOTE", L.GALLERY_EMOTE_CHANNEL },
  }, tooltip = L.GALLERY_TIP })
  local cards = {}
  local function pickCard(picked)
    for _, card in ipairs(cards) do card:setSelected(card == picked) end
    Gallery.layout()
  end
  local function galleryCard(title, selected)
    local card = UI.Card(parent, { title = title, caption = L.GALLERY_THEME, selected = selected,
      tooltip = L.GALLERY_TIP, onClick = function(picked) pickCard(picked) end,
      stage = function(stage)
        local mini = UI.Panel(stage, { kind = "inset" })
        mini.frame:SetPoint("TOPLEFT", stage, "TOPLEFT", 6, -6)
        mini.frame:SetPoint("BOTTOMRIGHT", stage, "BOTTOMRIGHT", -6, 6)
      end })
    cards[#cards + 1] = card
    return card
  end
  local idleCard = galleryCard(L.THEME_MODERN, false)
  local disabledCard = galleryCard(L.THEME_BLIZZARD, false)
  disabledCard:setEnabled(false)
  cardRow.parts = { segmented, galleryCard(L.THEME_STORYBOOK, true), idleCard, disabledCard }

  -- Text boxes and a dropdown.
  local editRow = addRow({})
  parent = editRow.frame
  editRow.parts = {
    UI.Edit(parent, { placeholder = L.GALLERY_EDIT_HINT, maxBytes = 255 }),
    UI.Edit(parent, { numeric = true, text = "30", width = 60 }),
    UI.Dropdown(parent, { value = "SAY", options = {
      { "SAY", L.GALLERY_SAY }, { "YELL", L.GALLERY_YELL }, { "EMOTE", L.GALLERY_EMOTE_CHANNEL },
    } }),
  }

  -- A line with variables, and what it shows.
  local areaRow = addRow({})
  parent = areaRow.frame
  Gallery.textArea = UI.TextArea(parent, { maxBytes = 255, lines = 3, onChange = function(text)
    Gallery.preview:setText(ns.Chips.display(text))
    Gallery.layout()
  end })
  Gallery.insertButton = UI.Button(parent, { text = L.INSERT_VARIABLE, kind = "plain", onClick = function()
    ns.Chips.menu(Gallery.insertButton.frame, function(token) Gallery.textArea:insert(token) end)
  end })
  Gallery.preview = UI.Label(parent, { text = ns.Chips.display(L("GALLERY_SAMPLE", SAMPLE)), wrap = true,
                                        width = PREVIEW_WIDTH })
  areaRow.parts = { Gallery.textArea, Gallery.insertButton, Gallery.preview }

  local dividerRow = addRow(nil, { divider = true })
  local divider = UI.Divider(dividerRow.frame)
  divider.frame:SetPoint("LEFT", dividerRow.frame, "LEFT", 0, 0)
  divider.frame:SetPoint("RIGHT", dividerRow.frame, "RIGHT", 0, 0)

  -- Popups: a menu, the pickers and a question.
  local popupRow = addRow({})
  parent = popupRow.frame
  Gallery.status = UI.Label(parent, { text = "", color = "muted" })
  Gallery.menuButton = UI.Button(parent, { text = L.GALLERY_MENU, kind = "plain", onClick = function()
    UI.Menu.open(Gallery.menuButton.frame, {
      { text = L.GALLERY_MENU_HEADER, header = true },
      { text = L.GALLERY_MENU_ITEM, onClick = function() showStatus(L.GALLERY_MENU_ITEM) end },
      { text = L.GALLERY_MENU_CHECKED, checked = true },
      { text = L.GALLERY_MENU_DISABLED, disabled = true },
      { divider = true },
      { text = L.GALLERY_MENU_SUB, submenu = {
        { text = L.GALLERY_MENU_ITEM, onClick = function() showStatus(L.GALLERY_MENU_ITEM) end },
      } },
    })
  end })
  Gallery.emoteButton = UI.Button(parent, { text = L("GALLERY_EMOTE", L.EMOTE_NONE), kind = "plain", onClick = function()
    ns.Pickers.emote(Gallery.emoteButton.frame, Gallery.emote, function(token)
      Gallery.emote = token or nil
      Gallery.emoteLabel = nil
      for _, emote in ipairs(ns.Data.emotes()) do if emote.token == token then Gallery.emoteLabel = emote.label end end
      Gallery.layout()
    end)
  end })
  Gallery.sceneButton = UI.Button(parent, { text = L.GALLERY_SCENE, kind = "plain", onClick = function()
    ns.Pickers.scene(Gallery.sceneButton.frame, function(id)
      local scene = ns.Store.scene(id)
      showStatus(L("GALLERY_PICKED", scene and ns.ScenePage.inert(scene.name) or ""))
    end)
  end })
  local ask = UI.Button(parent, { text = L.GALLERY_CONFIRM, kind = "danger", onClick = function()
    UI.Confirm(L.GALLERY_CONFIRM_TEXT, L.GALLERY_CONFIRM_YES, function() showStatus(L.GALLERY_CONFIRMED) end)
  end })
  popupRow.parts = { Gallery.menuButton, Gallery.emoteButton, Gallery.sceneButton, ask, Gallery.status }

  -- A long list.
  local listRow = addRow(nil, { list = true })
  Gallery.list = UI.List(listRow.frame, {
    create = function(row)
      row.stripe = row:CreateTexture(nil, "BACKGROUND")
      row.stripe:SetAllPoints(row)
      row.text = row:CreateFontString(nil, "OVERLAY")
      row.text:SetWordWrap(false)
      row.text:SetJustifyH("LEFT")
      row.text:SetPoint("LEFT", row, "LEFT", ROW_TEXT_INSET, 0)
      row.text:SetPoint("RIGHT", row, "RIGHT", -ROW_TEXT_INSET, 0)
    end,
    render = function(row, _, index)
      UI.font(row.text, "body")
      row.text:SetTextColor(Theme.color("ink"))
      row.text:SetText(L("GALLERY_ROW", index))
      if index % 2 == 0 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() else row.stripe:Hide() end
    end,
  })
  Gallery.list.frame:SetAllPoints(listRow.frame)
  local items = {}
  for i = 1, LIST_ROWS do items[i] = i end

  UI.restyle(Gallery.layout)   -- after every widget's own restyle, so their sizes are the new ones
  Gallery.list:setItems(items)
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
