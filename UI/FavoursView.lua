local _, ns = ...

-- The Favours view: the favour ledger (Core/Favours.lua), after Manners by Sacha (MIT licence).
-- Who buffed you, raised you or cured you, newest first, and what became of each: owed, returned
-- (and with what), let go, or thanked. A click on an owed favour lets it go. At the top, the buff
-- back card's switch and Ask my target; at the foot, Clear the ledger. Built on the window's first
-- use of the view. Lua 5.1 only.
local FavoursView = {}
local UI = ns.UI
local Theme = ns.Theme
local L = ns.L

local V = FavoursView
local STATE_W = 150   -- the room at a row's right for what became of the favour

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

local function onClick(favour, _, row)
  if favour.state ~= "owed" then return end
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
  put(V.askButton, "TOPRIGHT", f, "TOPRIGHT", -pad, -pad)
  put(V.blessings, "RIGHT", V.askButton.frame, "LEFT", -gap, 0)
  put(V.summary, "TOPLEFT", V.heading.frame, "BOTTOMLEFT", 0, -gap / 2)
  also(V.summary, "RIGHT", f, "RIGHT", -pad, 0)
  put(V.enable, "TOPLEFT", V.summary.frame, "BOTTOMLEFT", 0, -gap)
  put(V.clear, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, pad)
  put(V.status, "BOTTOMLEFT", f, "BOTTOMLEFT", pad, pad + (row - V.status.frame:GetHeight()) / 2)
  also(V.status, "RIGHT", V.clear.frame, "LEFT", -gap, 0)
  put(V.list, "TOPLEFT", V.enable.frame, "BOTTOMLEFT", 0, -gap)
  also(V.list, "BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, pad + row + gap)
end

function FavoursView.refresh()
  if not V.frame then return end
  local list = ns.Favours.ledger()
  V.summary:setText(summary(list))
  V.enable:set(ns.Favours.enabled())
  V.list:setItems(list)
  V.clear:setEnabled(#list > 0)
  V.blessings.frame:SetShown(isPaladin())
end

function FavoursView.build(parent)
  local f = CreateFrame("Frame", nil, parent)
  V.frame = f
  V.heading = UI.Label(f, { text = L.FAVOUR_HEADING, font = "head", color = "accent" })
  V.summary = UI.Label(f, { text = "", font = "small", color = "muted" })
  V.enable = UI.Check(f, { label = L.FAVOUR_ENABLE, tooltip = L.FAVOUR_ENABLE_TIP,
    onChange = function(on) ns.Store.setSetting("buffBack", on) end })
  V.askButton = UI.Button(f, { kind = "plain", text = L.FAVOUR_ASK, tooltip = L.FAVOUR_ASK_TIP, onClick = ask })
  V.blessings = UI.Button(f, { kind = "plain", text = L.FAVOUR_BLESSINGS, tooltip = L.FAVOUR_BLESSINGS_TIP,
    onClick = function() UI.Menu.open(V.blessings.frame, FavoursView.blessingMenu()) end })
  V.list = UI.List(f, { create = createRow, render = renderRow, onClick = onClick, empty = L.FAVOUR_EMPTY })
  V.status = UI.Label(f, { text = "", font = "small", color = "muted" })
  V.clear = UI.Button(f, { kind = "danger", text = L.FAVOUR_CLEAR, onClick = clear })
  UI.restyle(layout)
  f:SetScript("OnSizeChanged", ns.Guard.wrap(layout, "FavoursView.size"))
  return f
end

function FavoursView.show() FavoursView.refresh() end

ns.Bus.on("store.changed", function(what)
  if what == "favours" and V.frame and V.frame:IsVisible() then FavoursView.refresh() end
end)
ns.Bus.on("settings.changed", function(what)
  if what == "buffBack" and V.frame and V.frame:IsVisible() then FavoursView.refresh() end
end)

ns.Window.view("favours", { build = FavoursView.build, show = FavoursView.show, refresh = FavoursView.refresh })

ns.FavoursView = FavoursView
