local _, ns = ...

-- The icon picker: a popup with a filter box, a grid of icons a page at a time and "No icon".
-- The icons are the ones the game offers for macros (GetMacroIcons and GetMacroItemIcons), or a
-- short built-in list where a client has neither. Icons the game names by path are found by the
-- filter; an icon's own name typed in full (such as Spell_Holy_Heal) and Enter takes it, so an icon
-- the game lists only by number can still be chosen. Shared by the wheel editor and the scene page.
-- Built on first use and used again after.
local IconPicker = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local STRATA = "FULLSCREEN_DIALOG"
local CATCHER_LEVEL, POPUP_LEVEL = 2, 4
local COLS, ROWS = 8, 6
local CELL, CELL_GAP = 30, 4
local PER_PAGE = COLS * ROWS
local GRID_STEP = CELL + CELL_GAP              -- from one cell's corner to the next one's
local GRID_WIDTH = COLS * GRID_STEP - CELL_GAP
local ICON_INSET = 2                           -- between a cell's edge and its icon
local CROP_IN, CROP_OUT = 0.07, 0.93           -- texture coordinates that trim an icon's own frame
local ICON_PATH = "Interface\\Icons\\"

-- For a client with no macro icon list: everyday icons that every client has.
local FALLBACK = {
  "INV_Misc_QuestionMark", "Ability_Warrior_BattleShout", "Spell_Holy_Heal", "Spell_Holy_PrayerOfHealing",
  "Spell_Nature_Sleep", "Spell_Shadow_Charm", "INV_Drink_05", "INV_Misc_Food_15", "INV_Misc_Note_01",
  "INV_Misc_Book_09", "INV_Misc_Bag_08", "INV_Misc_Coin_01", "INV_Letter_15", "INV_Scroll_03",
  "INV_Sword_04", "INV_Shield_06", "INV_Staff_08", "INV_Misc_Head_Dragon_01", "Ability_Mount_RidingHorse",
  "Ability_Hunter_BeastCall", "Spell_Fire_Fire", "Spell_Frost_FrostBolt02", "Spell_Nature_Lightning",
  "Spell_Shadow_ShadowBolt", "Spell_Holy_HolyBolt", "Spell_Nature_HealingTouch", "Ability_Rogue_Disguise",
  "Ability_Stealth", "Ability_Warrior_Charge", "Ability_Warrior_Rampage", "Spell_Misc_Drink", "INV_Misc_Gem_Pearl_04",
  "INV_Misc_Flower_02", "INV_Misc_Herb_10", "INV_Misc_Fish_02", "INV_Misc_Toy_07", "INV_Misc_Ticket_Tarot_Madness",
  "INV_Misc_Spyglass_03", "INV_Misc_Map_01", "INV_Misc_Lantern_01", "Spell_Holy_MindVision", "Spell_Nature_Polymorph",
  "Ability_Racial_Cannibalize", "Achievement_Character_Human_Male", "INV_Misc_Groupneedmore", "Spell_Holy_Silence",
  "INV_Misc_Rune_01", "Trade_Fishing", "Trade_Herbalism", "Trade_Mining", "INV_Pick_02", "INV_Hammer_20",
}

local popup   -- { frame, panel, catcher, filter, cells, page, items, onPick, current, anchor }
local icons   -- every icon offered, built once: file ids and path names

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- The icons, read from the game once. A path the game gives without its folder gets it.
local function allIcons()
  if icons then return icons end
  icons = {}
  local seen = {}
  local function add(icon)
    if type(icon) == "string" and icon ~= "" and not icon:find("\\", 1, true) then icon = ICON_PATH .. icon end
    if (type(icon) == "number" or type(icon) == "string") and not seen[icon] then
      seen[icon] = true
      icons[#icons + 1] = icon
    end
  end
  for _, name in ipairs({ "GetMacroIcons", "GetMacroItemIcons" }) do
    local getIcons = _G[name]
    if type(getIcons) == "function" then
      local list = {}
      local ok = pcall(getIcons, list)
      if ok then for _, icon in ipairs(list) do add(icon) end end
    end
  end
  if #icons == 0 then for _, name in ipairs(FALLBACK) do add(name) end end
  return icons
end

-- The icons a filter text matches: a path holding it (ignoring case); every icon for no text.
local function matching(text)
  local needle = (text or ""):lower()
  if needle == "" then return allIcons() end
  local out = {}
  for _, icon in ipairs(allIcons()) do
    if type(icon) == "string" and icon:lower():find(needle, 1, true) then out[#out + 1] = icon end
  end
  return out
end

function IconPicker.close()
  if not popup then return end
  popup.onPick, popup.anchor = nil, nil
  for _, cell in ipairs(popup.cells) do cell.hover = false end
  if popup.frame:IsShown() then popup.frame:Hide() end
  if popup.catcher:IsShown() then popup.catcher:Hide() end
end

function IconPicker.isOpen() return popup ~= nil and popup.frame:IsShown() end

-- The picker's parts, or nil before it was first opened (for tests).
function IconPicker.popup() return popup end

local function pick(icon)
  local fn = popup.onPick
  IconPicker.close()
  if fn then fn(icon) end
end

local function pageCount() return math.max(1, math.ceil(#popup.items / PER_PAGE)) end

local function paint()
  local first = (popup.page - 1) * PER_PAGE
  for i, cell in ipairs(popup.cells) do
    local icon = popup.items[first + i]
    cell.icon = icon
    cell:SetShown(icon ~= nil)
    if icon then
      cell.tex:SetTexture(icon)
      cell.border.thickness = icon == popup.current and 2 or 1
      cell.border:setColors((cell.hover or icon == popup.current) and "accent" or "line", "page")
    end
  end
  popup.pageLabel:SetText(L("ICON_PAGE", popup.page, pageCount()))
  popup.prev:setEnabled(popup.page > 1)
  popup.next:setEnabled(popup.page < pageCount())
  popup.empty:SetShown(#popup.items == 0)
end

local function refilter(text)
  popup.items = matching(text)
  popup.page = 1
  paint()
end

local function turn(step)
  popup.page = math.max(1, math.min(pageCount(), popup.page + step))
  paint()
end

-- The listed icon whose name is text (ignoring case), if any.
local function listedNamed(text)
  local want = (ICON_PATH .. text):lower()
  for _, icon in ipairs(popup.items) do
    if type(icon) == "string" and icon:lower() == want then return icon end
  end
end

-- An icon's own name typed in full, as a path, when the game has it. Where the client cannot
-- look a path up, the name is taken on trust.
local function typedIcon(text)
  if not text:match("^[%w_]+$") then return nil end
  local path = ICON_PATH .. text
  if type(GetFileIDFromPath) == "function" then
    local ok, id = pcall(GetFileIDFromPath, path)
    if ok and not (type(id) == "number" and id > 0) then return nil end
  end
  return path
end

-- Enter: the one icon that matches; else the icon with that very name, listed or not; else the
-- first that matches. With none of them, the picker stays up and says nothing matches.
local function entered(text)
  text = ns.Schema.trim(text or "")
  if text == "" then return end
  local icon
  if #popup.items == 1 then
    icon = popup.items[1]
  else
    icon = listedNamed(text) or typedIcon(text) or popup.items[1]
  end
  if icon then pick(icon) return end
  popup.empty:Show()
  popup.filter:focus()   -- Enter let the focus go; the player goes on typing
end

local function layout()
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  popup.filter.frame:ClearAllPoints()
  popup.filter.frame:SetPoint("TOPLEFT", popup.frame, "TOPLEFT", pad, -pad)
  popup.filter.frame:SetPoint("TOPRIGHT", popup.frame, "TOPRIGHT", -pad, -pad)
  local top = pad + popup.filter.frame:GetHeight() + gap
  for i, cell in ipairs(popup.cells) do
    local col, row = (i - 1) % COLS, math.floor((i - 1) / COLS)
    cell:ClearAllPoints()
    cell:SetPoint("TOPLEFT", popup.frame, "TOPLEFT", pad + col * GRID_STEP, -(top + row * GRID_STEP))
  end
  popup.empty:ClearAllPoints()
  popup.empty:SetPoint("TOPLEFT", popup.frame, "TOPLEFT", pad, -top)
  UI.font(popup.empty, "small"); popup.empty:SetTextColor(Theme.color("muted"))
  UI.font(popup.pageLabel, "small"); popup.pageLabel:SetTextColor(Theme.color("muted"))
  UI.font(popup.hint, "small"); popup.hint:SetTextColor(Theme.color("muted"))
  local y = top + ROWS * GRID_STEP + gap
  popup.prev.frame:ClearAllPoints()
  popup.prev.frame:SetPoint("TOPLEFT", popup.frame, "TOPLEFT", pad, -y)
  popup.pageLabel:ClearAllPoints()
  popup.pageLabel:SetPoint("LEFT", popup.prev.frame, "RIGHT", gap, 0)
  popup.next.frame:ClearAllPoints()
  popup.next.frame:SetPoint("LEFT", popup.pageLabel, "RIGHT", gap, 0)
  popup.none.frame:ClearAllPoints()
  popup.none.frame:SetPoint("TOPRIGHT", popup.frame, "TOPRIGHT", -pad, -y)
  y = y + math.max(popup.none.frame:GetHeight(), popup.prev.frame:GetHeight()) + gap
  popup.hint:ClearAllPoints()
  popup.hint:SetPoint("TOPLEFT", popup.frame, "TOPLEFT", pad, -y)
  popup.hint:SetWidth(GRID_WIDTH)
  popup.frame:SetSize(2 * pad + GRID_WIDTH, y + (popup.hint:GetStringHeight() or 0) + pad)
end

local function buildCell(i)
  local cell = CreateFrame("Button", nil, popup.frame)
  cell:SetSize(CELL, CELL)
  cell:EnableMouse(true)
  cell:RegisterForClicks("LeftButtonUp")
  cell.border = UI.border(cell, "line", "page", nil, 1)
  cell.tex = cell:CreateTexture(nil, "ARTWORK")
  cell.tex:SetPoint("TOPLEFT", cell, "TOPLEFT", ICON_INSET, -ICON_INSET)
  cell.tex:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", -ICON_INSET, ICON_INSET)
  cell.tex:SetTexCoord(CROP_IN, CROP_OUT, CROP_IN, CROP_OUT)
  script(cell, "OnClick", function() if cell.icon then pick(cell.icon) end end, "IconPicker.pick")
  script(cell, "OnEnter", function()
    cell.hover = true
    cell.border:tint("accent")
  end, "IconPicker.enter")
  script(cell, "OnLeave", function()
    cell.hover = false
    cell.border:tint(cell.icon == popup.current and "accent" or "line")
  end, "IconPicker.leave")
  script(cell, "OnHide", function() cell.hover = false end, "IconPicker.cellHide")
  popup.cells[i] = cell
end

local function build()
  popup = { cells = {}, items = {}, page = 1 }
  local catcher = CreateFrame("Button", "MummerIconCatcher", UIParent)
  popup.catcher = catcher
  catcher:SetAllPoints(UIParent)
  catcher:SetFrameStrata(STRATA)
  catcher:SetFrameLevel(CATCHER_LEVEL)
  catcher:EnableMouse(true)
  catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  catcher:Hide()
  script(catcher, "OnClick", function() IconPicker.close() end, "IconPicker.outside")
  UI.swallowWheel(catcher)
  script(catcher, "OnUpdate", function()
    if popup.anchor and not popup.anchor:IsVisible() then IconPicker.close() end
  end, "IconPicker.watch")

  local panel = UI.Panel(UIParent, { kind = "popup" })
  popup.panel, popup.frame = panel, panel.frame
  local frame = panel.frame
  frame:SetFrameStrata(STRATA)
  frame:SetFrameLevel(POPUP_LEVEL)
  if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
  frame:Hide()
  frame:EnableMouseWheel(true)
  script(frame, "OnMouseWheel", function(_, delta) turn(delta < 0 and 1 or -1) end, "IconPicker.wheel")
  script(frame, "OnHide", function() IconPicker.close() end, "IconPicker.hidden")

  popup.filter = UI.Edit(frame, { placeholder = L.ICON_FILTER, onChange = refilter, onEnter = entered,
    onEscape = function() IconPicker.close() end })
  for i = 1, PER_PAGE do buildCell(i) end
  popup.empty = frame:CreateFontString(nil, "OVERLAY")
  UI.font(popup.empty, "small")
  popup.empty:SetText(L.ICON_NO_MATCH)
  popup.prev = UI.IconButton(frame, { glyph = L.GLYPH_PREV, tooltip = L.ICON_PREV_TIP, onClick = function() turn(-1) end })
  popup.pageLabel = frame:CreateFontString(nil, "OVERLAY")
  UI.font(popup.pageLabel, "small")
  popup.next = UI.IconButton(frame, { glyph = L.GLYPH_NEXT, tooltip = L.ICON_NEXT_TIP, onClick = function() turn(1) end })
  popup.none = UI.Button(frame, { text = L.ICON_NONE, kind = "plain", onClick = function() pick(false) end })
  popup.hint = frame:CreateFontString(nil, "OVERLAY")
  popup.hint:SetWordWrap(true)
  popup.hint:SetJustifyH("LEFT")
  UI.font(popup.hint, "small")
  popup.hint:SetText(L.ICON_HINT)
  UI.onEscape(frame, function() IconPicker.close() end, catcher)
  UI.escapePopup(catcher, function() IconPicker.close() end)
  UI.restyle(function() if popup then layout() end end)
  layout()
end

-- The popup is drawn at its anchor's scale, so it matches the window it belongs to.
local function anchorScale(anchor)
  local uiScale = UIParent:GetEffectiveScale()
  if anchor and uiScale > 0 then
    local scale = anchor:GetEffectiveScale() / uiScale
    if scale > 0 then return scale end
  end
  return 1
end

-- Under the anchor, left edges in line, above it where there is no room below; kept on screen.
local function place(anchor, scale)
  local frame = popup.frame
  local screenW, screenH = UIParent:GetWidth() / scale, UIParent:GetHeight() / scale
  local width, height = frame:GetWidth(), frame:GetHeight()
  local x, y = (screenW - width) / 2, (screenH + height) / 2
  local left, bottom, top
  if anchor then left, bottom, top = anchor:GetLeft(), anchor:GetBottom(), anchor:GetTop() end
  if left and bottom and top then
    local ratio = anchor:GetEffectiveScale() / UIParent:GetEffectiveScale() / scale
    left, bottom, top = left * ratio, bottom * ratio, top * ratio
    x, y = left, bottom
    if y - height < 0 and top + height <= screenH then y = top + height end
  end
  if x + width > screenW then x = screenW - width end
  if x < 0 then x = 0 end
  if y > screenH then y = screenH end
  if y - height < 0 then y = height end
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, y)
end

-- Open the picker at anchor (nil: the middle of the screen). current: the icon chosen now, marked.
-- onPick(icon) is called with the icon chosen (a path or a file id), or with false for "No icon".
-- Escape, a click elsewhere or the anchor hiding closes it without a call.
function IconPicker.open(anchor, current, onPick)
  if not popup then build() end
  UI.Menu.close()
  if ns.Pickers then ns.Pickers.close() end
  IconPicker.close()
  popup.anchor, popup.onPick, popup.current = anchor, onPick, current
  local scale = anchorScale(anchor)
  if popup.frame:GetScale() ~= scale then
    popup.frame:SetScale(scale)
    popup.panel.border:paint()
  end
  layout()
  place(anchor, scale)
  popup.catcher:Show()
  popup.frame:Show()
  popup.filter:set("")
  refilter("")
  -- Open on the page holding the icon chosen now.
  for i, icon in ipairs(popup.items) do
    if icon == current then popup.page = math.floor((i - 1) / PER_PAGE) + 1; paint() break end
  end
  popup.filter:focus()
  return true
end

ns.Bus.on("store.changed", function(what)
  if what == "active" and IconPicker.isOpen() then IconPicker.close() end
end)

ns.IconPicker = IconPicker
