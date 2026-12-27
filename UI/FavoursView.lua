local _, ns = ...

-- The Favors view, after Manners by Sacha (MIT license). Two pages:
--   Ledger (Core/Favours.lua): who buffed you, raised you or cured you, newest first, and what
--   became of each: owed, returned (and with what), let go, or thanked. A click on an owed favor
--   lets it go. At the foot, Clear the ledger.
--   Goals (Core/Achievements.lua): this week's three goals, then every goal with how far along it
--   is, under the rank and points.
-- At the top, the buff back card's switch, Ask my target and, for a paladin, Blessings. Built on
-- the window's first use of the view. Lua 5.1 only.
local FavoursView = {}
local UI = ns.UI
local Theme = ns.Theme
local L = ns.L

local V = FavoursView
local page = "ledger"   -- "ledger" or "goals"
local STATE_W = 150   -- the room at a row's right for what became of the favor

local STATE_KEYS = { owed = "FAVOUR_STATE_OWED", returned = "FAVOUR_STATE_RETURNED", letgo = "FAVOUR_STATE_LETGO",
  thanked = "FAVOUR_STATE_THANKED" }
local KIND_KEYS = { buff = "FAVOUR_KIND_BUFF", rez = "FAVOUR_KIND_REZ", cure = "FAVOUR_KIND_CURE" }

local function inert(s) return ns.ScenePage.inert(s) end

-- How long ago a time() was, in words.
function FavoursView.ago(at)
  local seconds = time() - (tonumber(at) or time())
  if seconds < 60 then return L.AGO_NOW end
  if seconds < 3600 then return L("AGO_MINUTES", math.floor(seconds / 60)) end
  if seconds < 86400 then return L("AGO_HOURS", math.floor(seconds / 3600)) end
  return L("AGO_DAYS", math.floor(seconds / 86400))
end

-- "Romeo: Arcane Intellect, 5 minutes ago"
function FavoursView.rowText(favour)
  local who = inert(ns.Comm.shortName(favour.name) or favour.name)
  local what = favour.buff and inert(favour.buff) or L[KIND_KEYS[favour.kind]]
  return L("FAVOUR_ROW", who, what, FavoursView.ago(favour.at))
end

function FavoursView.stateText(favour)
  if favour.state == "returned" and favour.gave then return L("FAVOUR_STATE_GAVE", inert(favour.gave)) end
  return L[STATE_KEYS[favour.state]]
end

local function summary(list)
  local counts = { owed = 0, returned = 0, letgo = 0, thanked = 0 }
  for _, favour in ipairs(list) do counts[favour.state] = counts[favour.state] + 1 end
  return L("FAVOUR_SUMMARY", #list, counts.owed, counts.returned)
end

----------------------------------------------------------------------------------------------------
-- Rows
----------------------------------------------------------------------------------------------------

local function createRow(row)
  row.stripe = row:CreateTexture(nil, "BACKGROUND")
  row.stripe:SetAllPoints(row)
  row.text = row:CreateFontString(nil, "OVERLAY")
  row.text:SetWordWrap(false)
  row.text:SetJustifyH("LEFT")
  row.side = row:CreateFontString(nil, "OVERLAY")
  row.side:SetWordWrap(false)
  row.side:SetJustifyH("RIGHT")
end

local function renderRow(row, favour, index)
  local gap = Theme.metric("gap")
  UI.font(row.text, "body")
  UI.font(row.side, "small")
  row.stripe:Hide()
  if index % 2 == 0 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() end
  row.side:ClearAllPoints()
  row.side:SetPoint("RIGHT", row, "RIGHT", -gap, 0)
  row.side:SetWidth(STATE_W)
  row.side:SetText(FavoursView.stateText(favour))
  row.side:SetTextColor(Theme.color(favour.state == "owed" and "accent" or "muted"))
  row.text:ClearAllPoints()
  row.text:SetPoint("LEFT", row, "LEFT", gap, 0)
  row.text:SetPoint("RIGHT", row.side, "LEFT", -gap, 0)
  row.text:SetText(FavoursView.rowText(favour))
  row.text:SetTextColor(Theme.color("ink"))
end

-- The Goals page's rows: a heading, then { goal, have } for each goal.
function FavoursView.goalItems()
  local A = ns.Achievements
  local items = { { head = L("GOAL_WEEK_HEAD", A.streak()) } }
  for _, goal in ipairs(A.weekly()) do items[#items + 1] = { goal = goal, have = A.weekCount(goal.deed), weekly = true } end
  items[#items + 1] = { head = L.GOAL_ALL_HEAD }
  for _, goal in ipairs(A.GOALS) do
    items[#items + 1] = { goal = goal, have = A.count(goal.deed), reached = A.reached(goal.key) }
  end
  return items
end

function FavoursView.goalText(item)
  if item.head then return item.head end
  return L["GOAL_" .. item.goal.key]
end

function FavoursView.goalSide(item)
  if item.head then return "" end
  if item.reached or item.have >= item.goal.count then return L.GOAL_DONE end
  return L("GOAL_PROGRESS", item.have, item.goal.count)
end

local function renderGoal(row, item, index)
  local gap = Theme.metric("gap")
  UI.font(row.text, item.head and "head" or "body")
  UI.font(row.side, "small")
  row.stripe:Hide()
  if not item.head and index % 2 == 0 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() end
  row.side:ClearAllPoints()
  row.side:SetPoint("RIGHT", row, "RIGHT", -gap, 0)
  row.side:SetWidth(STATE_W)
  local side = FavoursView.goalSide(item)
  row.side:SetText(side)
  row.side:SetTextColor(Theme.color(side == L.GOAL_DONE and "accent" or "muted"))
  row.text:ClearAllPoints()
  row.text:SetPoint("LEFT", row, "LEFT", item.head and 0 or gap, 0)
  row.text:SetPoint("RIGHT", row.side, "LEFT", -gap, 0)
  row.text:SetText(FavoursView.goalText(item))
  row.text:SetTextColor(Theme.color(item.head and "accent" or "ink"))
end

local function render(row, item, index)
  if page == "goals" then renderGoal(row, item, index) else renderRow(row, item, index) end
end

local function onClick(favour, _, row)
  if page ~= "ledger" or favour.state ~= "owed" then return end
  UI.Menu.open(row, { { text = L.FAVOUR_LET_GO, onClick = function() ns.Favours.letGo(favour.id) end } })
end

----------------------------------------------------------------------------------------------------
-- The view
----------------------------------------------------------------------------------------------------

local function ask()
  local ok, message = ns.Favours.ask("target")
  V.status:setText(message or "")
  V.status:setColor(ok and "muted" or "danger")
end

-- A paladin's menu: each class, and under it the blessings this paladin knows for it.
local CLASS_KEYS = {}
for _, class in ipairs(ns.Data.Blessings.classes) do CLASS_KEYS[class] = "FAVOUR_CLASS_" .. class end

local function knownBlessings()
  local out = {}
  for _, id in ipairs(ns.Data.Blessings.spells) do
    local name = ns.Client.knowsSpell(id) and ns.Client.spellName(id)
    if name then out[#out + 1] = { id = id, name = name } end
  end
  return out
end

function FavoursView.blessingMenu()
  local known, entries = knownBlessings(), {}
  for _, class in ipairs(ns.Data.Blessings.classes) do
    local current = ns.Favours.blessingFor(class)
    local sub = {}
    for _, blessing in ipairs(known) do
      sub[#sub + 1] = { text = blessing.name, checked = current == blessing.id,
        onClick = function() ns.Favours.pickBlessing(class, blessing.id) end }
    end
    entries[#entries + 1] = { text = L[CLASS_KEYS[class]], submenu = sub }
  end
  return entries
end

local function isPaladin()
  local _, class = UnitClass("player")
  return ns.Client.readString(class) == "PALADIN" and #knownBlessings() > 0
end

local function clear()
  UI.Confirm(L.FAVOUR_CLEAR_CONFIRM, L.FAVOUR_CLEAR, function() ns.Favours.clear() end)
end

local function put(widget, point, relative, relativePoint, x, y)
  widget.frame:ClearAllPoints()
  widget.frame:SetPoint(point, relative, relativePoint, x or 0, y or 0)
end

local function also(widget, point, relative, relativePoint, x, y)
  widget.frame:SetPoint(point, relative, relativePoint, x or 0, y or 0)
end

local function layout()
  local f = V.frame
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  put(V.heading, "TOPLEFT", f, "TOPLEFT", pad, -pad)
  put(V.tabLedger, "LEFT", V.heading.frame, "RIGHT", gap * 2, 0)
  put(V.tabGoals, "LEFT", V.tabLedger.frame, "RIGHT", gap, 0)
  put(V.askButton, "TOPRIGHT", f, "TOPRIGHT", -pad, -pad)
  put(V.blessings, "RIGHT", V.askButton.frame, "LEFT", -gap, 0)
  local innerW = math.max(120, (f:GetWidth() or 0) - pad * 2)
  put(V.summary, "TOPLEFT", V.heading.frame, "BOTTOMLEFT", 0, -gap / 2)
  also(V.summary, "TOPRIGHT", V.heading.frame, "BOTTOMLEFT", innerW, -gap / 2)
  put(V.enable, "TOPLEFT", V.summary.frame, "BOTTOMLEFT", 0, -gap)
  put(V.services, "LEFT", V.enable.frame, "RIGHT", gap * 2, 0)
  put(V.positionBtn, "TOPLEFT", V.enable.frame, "BOTTOMLEFT", 0, -gap / 2)
  put(V.resetPosBtn, "LEFT", V.positionBtn.frame, "RIGHT", gap, 0)
  put(V.mannersLedger, "TOPRIGHT", V.positionBtn.frame, "BOTTOMLEFT", innerW, -gap / 2)
  put(V.manners, "TOPLEFT", V.positionBtn.frame, "BOTTOMLEFT", 0, -gap / 2)
  also(V.manners, "TOPRIGHT", V.mannersLedger.frame, "TOPLEFT", -gap, 0)
  V.manners:fit()
  put(V.clear, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, pad)
  put(V.status, "BOTTOMLEFT", f, "BOTTOMLEFT", pad, pad + (row - V.status.frame:GetHeight()) / 2)
  also(V.status, "RIGHT", V.clear.frame, "LEFT", -gap, 0)
  local mannersH = V.manners.frame:IsShown()
    and (math.max(V.manners.frame:GetHeight(), V.mannersLedger.frame:GetHeight()) + gap / 2) or 0
  put(V.list, "TOPLEFT", V.positionBtn.frame, "BOTTOMLEFT", 0, -(mannersH + gap))
  also(V.list, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, pad + row + gap)
end

function FavoursView.refresh()
  if not V.frame then return end
  local manners = ns.Manners and ns.Manners.present()
  V.enable:set(ns.Favours.enabled())
  V.enable:setEnabled(not manners)
  V.services:set(ns.Services.enabled())
  V.services:setEnabled(not (ns.Manners and ns.Manners.handlesServices()))
  local previewing = ns.BuffBack and ns.BuffBack.previewing()
  V.positionBtn:setText(previewing and L.FAVOUR_POSITION_DONE or L.FAVOUR_POSITION)
  V.positionBtn:setEnabled(not manners)
  V.resetPosBtn:setEnabled(not manners and ns.Store.settings().buffBackAt ~= nil)
  V.manners.frame:SetShown(manners and true or false)
  V.mannersLedger.frame:SetShown(manners and true or false)
  layout()
  V.blessings.frame:SetShown(isPaladin())
  V.tabLedger:setEnabled(page ~= "ledger")
  V.tabGoals:setEnabled(page ~= "goals")
  V.clear.frame:SetShown(page == "ledger")
  if page == "goals" then
    local A = ns.Achievements
    V.summary:setText(L("GOAL_SUMMARY", A.rankName(), A.points()))
    V.list:setItems(FavoursView.goalItems())
  else
    local list = ns.Favours.ledger()
    V.summary:setText(summary(list))
    V.list:setItems(list)
    V.clear:setEnabled(#list > 0)
  end
end

-- Show a page: "ledger" or "goals".
function FavoursView.page(name)
  if name ~= "ledger" and name ~= "goals" then return end
  page = name
  if V.list then V.list.top = 1 end
  FavoursView.refresh()
end

function FavoursView.build(parent)
  local f = CreateFrame("Frame", nil, parent)
  V.frame = f
  V.heading = UI.Label(f, { text = L.FAVOUR_HEADING, font = "head", color = "accent" })
  V.summary = UI.Label(f, { text = "", font = "small", color = "muted" })
  V.enable = UI.Check(f, { label = L.FAVOUR_ENABLE, tooltip = L.FAVOUR_ENABLE_TIP,
    onChange = function(on) ns.Store.setSetting("buffBack", on) end })
  V.services = UI.Check(f, { label = L.FAVOUR_SERVICES, tooltip = L.FAVOUR_SERVICES_TIP,
    onChange = function(on) ns.Store.setSetting("services", on) end })
  V.positionBtn = UI.Button(f, { kind = "plain", text = L.FAVOUR_POSITION, tooltip = L.FAVOUR_POSITION_TIP,
    onClick = function()
      local ok, err = ns.BuffBack.setPreview(not ns.BuffBack.previewing())
      if not ok and err then V.status:setText(err); V.status:setColor("danger") end
    end })
  V.resetPosBtn = UI.Button(f, { kind = "plain", text = L.FAVOUR_RESET_POS, tooltip = L.FAVOUR_RESET_POS_TIP,
    onClick = function() ns.BuffBack.resetPosition() end })
  V.askButton = UI.Button(f, { kind = "plain", text = L.FAVOUR_ASK, tooltip = L.FAVOUR_ASK_TIP, onClick = ask })
  V.blessings = UI.Button(f, { kind = "plain", text = L.FAVOUR_BLESSINGS, tooltip = L.FAVOUR_BLESSINGS_TIP,
    onClick = function() UI.Menu.open(V.blessings.frame, FavoursView.blessingMenu()) end })
  V.manners = UI.Label(f, { text = L.FAVOUR_MANNERS, font = "small", color = "muted", wrap = true })
  V.mannersLedger = UI.Button(f, { kind = "plain", text = L.FAVOUR_MANNERS_LEDGER,
    onClick = function() ns.Manners.openLedger() end })
  V.tabLedger = UI.Button(f, { kind = "plain", text = L.FAVOUR_TAB_LEDGER, onClick = function() FavoursView.page("ledger") end })
  V.tabGoals = UI.Button(f, { kind = "plain", text = L.FAVOUR_TAB_GOALS, onClick = function() FavoursView.page("goals") end })
  V.list = UI.List(f, { create = createRow, render = render, onClick = onClick, empty = L.FAVOUR_EMPTY })
  V.status = UI.Label(f, { text = "", font = "small", color = "muted" })
  V.clear = UI.Button(f, { kind = "danger", text = L.FAVOUR_CLEAR, onClick = clear })
  UI.restyle(layout)
  f:SetScript("OnSizeChanged", ns.Guard.wrap(layout, "FavoursView.size"))
  return f
end

function FavoursView.show()
  if V.status then V.status:setText("") end
  FavoursView.refresh()
end

ns.Bus.on("goals.changed", function()
  if V.frame and V.frame:IsVisible() then FavoursView.refresh() end
end)
ns.Bus.on("buffback.preview", function()
  if V.frame and V.frame:IsVisible() then FavoursView.refresh() end
end)

ns.Window.view("favours", { build = FavoursView.build, show = FavoursView.show, refresh = FavoursView.refresh })

ns.FavoursView = FavoursView
