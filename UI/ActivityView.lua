local _, ns = ...

-- The Activity view: the activity log, newest first. Each row: the time, the scene's name (a click
-- opens the scene), what happened, and for a run of the same outcome how many times. A filter
-- (All, Said, Not said) and Clear above. New entries come in at the top while the view is up; a
-- view scrolled down keeps what it shows. Built on the window's first use of the view. Lua 5.1 only.
local Activity = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local FILTER_W = 130
local TIME_W = 62          -- "23:59:59" in the small font, and a little room
local SCENE_W = 110        -- the scene's name is cut to this
local COUNT_W = 36
local ROW_PAD = 4

local filter = "all"
local A = Activity

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

-- The width a font string's text wants on one line, not held to the frame it is anchored in (a row
-- used again would otherwise measure a longer name by the last one's width).
local function textWidth(fontString)
  if fontString.GetUnboundedStringWidth then return fontString:GetUnboundedStringWidth() end
  return fontString:GetStringWidth()
end

local function fontSize(object)
  local _, size = object:GetFont()
  return size or 12
end

local function passes(entry)
  if filter == "said" then return entry.outcome == "said" end
  if filter == "notsaid" then return entry.outcome ~= "said" end
  return true
end

local function collect()
  local out = {}
  for _, entry in ipairs(ns.Log.entries()) do
    if passes(entry) then out[#out + 1] = entry end
  end
  return out
end

-- What happened, without the count (the row shows that on its own). The scene's name and the line
-- said may hold a "|", which must start no escape code (the LOG_ phrases themselves hold none).
local function describe(entry)
  return ns.ScenePage.inert(ns.Log.describe(entry, 1))
end

local function clock(entry)
  if type(date) ~= "function" or type(entry.wall) ~= "number" then return "" end
  local ok, text = pcall(date, L.ACTIVITY_TIME, entry.wall)
  return ok and type(text) == "string" and text or ""
end

-- Where the description goes in a row of rowW: its left and its width.
local function descBox(rowW)
  local gap = Theme.metric("gap")
  local left = TIME_W + gap + SCENE_W + gap
  return left, math.max(1, rowW - left - gap - COUNT_W)
end

----------------------------------------------------------------------------------------------------
-- Rows
----------------------------------------------------------------------------------------------------

local function createRow(row)
  row.stripe = row:CreateTexture(nil, "BACKGROUND")
  row.stripe:SetAllPoints(row)
  row.time = row:CreateFontString(nil, "OVERLAY")
  row.time:SetWordWrap(false)
  row.time:SetJustifyH("LEFT")
  row.scene = CreateFrame("Button", nil, row)
  row.sceneText = row.scene:CreateFontString(nil, "OVERLAY")
  row.sceneText:SetWordWrap(false)
  row.sceneText:SetJustifyH("LEFT")
  row.sceneText:SetPoint("TOPLEFT", row.scene, "TOPLEFT", 0, 0)
  row.sceneText:SetPoint("BOTTOMRIGHT", row.scene, "BOTTOMRIGHT", 0, 0)
  UI.Tooltip.attach(row.scene, L.ACTIVITY_SCENE_TIP)
  script(row.scene, "OnClick", function(button)
    local id = button.sceneId
    if id and ns.Store.scene(id) then ns.Window.showScene(id) end
  end, "Activity.scene")
  row.desc = row:CreateFontString(nil, "OVERLAY")
  row.desc:SetWordWrap(true)
  row.desc:SetJustifyH("LEFT")
  row.desc:SetJustifyV("TOP")
  if row.desc.SetNonSpaceWrap then row.desc:SetNonSpaceWrap(true) end
  row.count = row:CreateFontString(nil, "OVERLAY")
  row.count:SetWordWrap(false)
  row.count:SetJustifyH("RIGHT")
end

local function renderRow(row, entry, index)
  local gap = Theme.metric("gap")
  local rowW = row:GetWidth()
  UI.font(row.time, "small"); UI.font(row.sceneText, "body"); UI.font(row.desc, "body"); UI.font(row.count, "small")
  local size = fontSize(row.desc)
  local top = ROW_PAD / 2
  if index % 2 == 1 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() else row.stripe:Hide() end

  row.time:SetTextColor(Theme.color("muted"))
  row.time:SetText(clock(entry))
  row.time:ClearAllPoints()
  row.time:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(top + (size - fontSize(row.time)) / 2))
  row.time:SetWidth(TIME_W)

  local scene = entry.sceneId ~= nil and ns.Store.scene(entry.sceneId) or nil
  local sceneButton = row.scene
  sceneButton.sceneId = scene and scene.id or nil
  if scene then
    row.sceneText:SetTextColor(Theme.color("accent"))
    row.sceneText:SetText(ns.ScenePage.inert(scene.name))
    local sceneW = math.min(SCENE_W, math.max(1, textWidth(row.sceneText) or SCENE_W))
    sceneButton:ClearAllPoints()
    sceneButton:SetPoint("TOPLEFT", row, "TOPLEFT", TIME_W + gap, -top)
    sceneButton:SetSize(sceneW, size)
    sceneButton:Show()
  else
    sceneButton:Hide()
  end

  local left, descW = descBox(rowW)
  row.desc:SetTextColor(Theme.color("ink"))
  row.desc:ClearAllPoints()
  row.desc:SetPoint("TOPLEFT", row, "TOPLEFT", left, -top)
  row.desc:SetWidth(descW)
  row.desc:SetText(describe(entry))

  local count = tonumber(entry.count)
  row.count:SetTextColor(Theme.color("muted"))
  row.count:ClearAllPoints()
  row.count:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, -(top + (size - fontSize(row.count)) / 2))
  row.count:SetWidth(COUNT_W)
  if count and count > 1 then
    row.count:SetText(L("ACTIVITY_COUNT", count))
    row.count:Show()
  else
    row.count:SetText("")
    row.count:Hide()
  end
end

-- How tall an entry's row is in width: its description wrapped there.
local function rowHeight(entry, _, width)
  local measure = A.measure
  UI.font(measure, "body")
  local _, descW = descBox(width)
  measure:SetWidth(descW)
  measure:SetText(describe(entry))
  local textH = measure:GetStringHeight() or fontSize(measure)
  return math.max(Theme.metric("row"), textH + ROW_PAD)
end

----------------------------------------------------------------------------------------------------
-- The view
----------------------------------------------------------------------------------------------------

-- Draw the list again from the log. A view scrolled down keeps showing the entries it showed:
-- for each new one above them its top moves down one.
local function reload()
  if not A.list then return end
  local list = A.list
  local before = list.items[list.top]
  local items = collect()
  if before and list.top > 1 then
    for i, entry in ipairs(items) do
      if entry == before then list.top = i break end
    end
  end
  list:setItems(items)
end

local function layout()
  if not A.frame then return end
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  local f = A.frame
  A.heading.frame:ClearAllPoints()
  A.heading.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -(pad + (row - A.heading.frame:GetHeight()) / 2))
  A.clear.frame:ClearAllPoints()
  A.clear.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -pad)
  A.filter.frame:ClearAllPoints()
  A.filter.frame:SetPoint("TOPRIGHT", A.clear.frame, "TOPLEFT", -gap, 0)
  A.used.frame:ClearAllPoints()
  A.used.frame:SetPoint("TOPRIGHT", A.filter.frame, "TOPLEFT", -gap, 0)
  A.list.frame:ClearAllPoints()
  A.list.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -(pad + row + gap))
  A.list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, pad)
end

-- One row of the Most used menu: a scene or emote and how often this voice played it.
local function usedText(item)
  if item.kind == "scene" then
    local scene = ns.Store.scene(item.id)
    return L("ACTIVITY_USED_ROW", scene and ns.ScenePage.inert(scene.name) or L.ACTIVITY_USED_GONE, item.count)
  end
  return L("ACTIVITY_USED_ROW", ns.ScenePage.emoteText(item.token), item.count)
end

-- The Most used menu: the scenes and emotes this voice plays most (from the wheel, keys, /mum and
-- its action bar buttons), with a way to put them on a new wheel page or start counting again.
function Activity.mostUsedItems()
  local list = ns.Store.mostUsed()
  local items = { { text = L.ACTIVITY_USED_HEADING, header = true } }
  for _, item in ipairs(list) do
    items[#items + 1] = { text = usedText(item), onClick = function() ns.Wheel.playSlot(item) end }
  end
  if #list == 0 then items[#items + 1] = { text = L.ACTIVITY_USED_NONE, disabled = true } end
  items[#items + 1] = { divider = true }
  items[#items + 1] = { text = L.ACTIVITY_USED_FILL, disabled = #list == 0, onClick = function()
    local page = ns.Store.fillPageWithMostUsed()
    if page then print(L("ACTIVITY_USED_FILLED", page)) else print(L.ACTIVITY_USED_NO_ROOM) end
  end }
  items[#items + 1] = { text = L.ACTIVITY_USED_CLEAR, disabled = #list == 0, onClick = function()
    UI.Confirm(L.ACTIVITY_USED_CLEAR_Q, L.ACTIVITY_USED_CLEAR, function() ns.Store.clearUsage() end)
  end }
  return items
end

-- What an empty list says: nothing yet, or under a filter that hides everything, how to see it all.
local function emptyText()
  return filter == "all" and L.ACTIVITY_EMPTY or L.ACTIVITY_EMPTY_FILTER
end

function Activity.build(parent)
  local f = CreateFrame("Frame", nil, parent)
  A.frame = f
  A.measure = f:CreateFontString(nil, "OVERLAY")
  A.measure:SetWordWrap(true)
  if A.measure.SetNonSpaceWrap then A.measure:SetNonSpaceWrap(true) end
  A.measure:Hide()
  A.heading = UI.Label(f, { text = L.ACTIVITY_HEADING, font = "head", color = "accent" })
  A.clear = UI.Button(f, { text = L.ACTIVITY_CLEAR, kind = "plain", tooltip = L.ACTIVITY_CLEAR_TIP,
    onClick = function() ns.Log.clear() end })
  A.used = UI.Button(f, { text = L.ACTIVITY_USED, kind = "plain", tooltip = L.ACTIVITY_USED_TIP,
    onClick = function(button) UI.Menu.open(button.frame, Activity.mostUsedItems()) end })
  A.filter = UI.Dropdown(f, { width = FILTER_W, value = filter, tooltip = L.ACTIVITY_FILTER_TIP, options = {
    { value = "all", text = L.ACTIVITY_FILTER_ALL },
    { value = "said", text = L.ACTIVITY_FILTER_SAID },
    { value = "notsaid", text = L.ACTIVITY_FILTER_NOT_SAID },
  }, onChange = function(value)
    filter = value
    A.list.emptyText = emptyText()
    A.list.emptyLabel:setText(A.list.emptyText)
    A.list.top = 1
    reload()
  end })
  A.list = UI.List(f, { rowHeight = rowHeight, create = createRow, render = renderRow, empty = emptyText() })
  UI.restyle(layout)
  return f
end

function Activity.show()
  if not A.list then return end
  A.list.top = 1
  reload()
end

function Activity.refresh()
  reload()
end

local function live()
  if A.frame and A.frame:IsVisible() then reload() end
end
ns.Bus.on("log.added", live)
ns.Bus.on("log.cleared", live)

ns.Window.view("activity", { build = Activity.build, show = Activity.show, refresh = Activity.refresh })

ns.ActivityView = Activity
