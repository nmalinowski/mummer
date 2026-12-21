local _, ns = ...

-- The Journal view: the zone tales you have heard, region by region. Each zone shows how many of
-- its tales you have heard; a click on a zone you have heard something in opens its tales, and the
-- ones still to hear show as "???". Tales count as heard when Mummer tells them ({lore}, the Local
-- lore scene or /mum lore). Built on the window's first use of the view. Lua 5.1 only.
local Journal = {}
local UI = ns.UI
local Theme = ns.Theme
local L = ns.L

local ROW_PAD = 6
local INDENT = 14
local COUNT_W = 60     -- the room kept at a row's right for a zone's count

local J = Journal
local openZones = {}   -- [zone] = true for a zone whose tales are shown

local function fontSize(object)
  local _, size = object:GetFont()
  return size or 12
end

local function talesOf(zone)
  local data = ns.Data and ns.Data.Lore
  return data and data.enUS and data.enUS[zone] or {}
end

-- The tales of a zone heard, and how many. A saved number past the zone's own tales (a tale the
-- data no longer has) is not counted, so the count never passes the total.
local function heardSet(zone, total)
  local set, count = {}, 0
  for _, taleIndex in ipairs(ns.Store.loreHeard()[zone] or {}) do
    if taleIndex <= total then set[taleIndex] = true count = count + 1 end
  end
  return set, count
end

-- The rows: a region heading, then each zone, then the tales of an open zone.
local function collect()
  local items = {}
  for _, region in ipairs(ns.Data and ns.Data.LoreRegions or {}) do
    items[#items + 1] = { kind = "region", key = region.key }
    for _, zone in ipairs(region.zones) do
      local tales = talesOf(zone)
      local heard, count = heardSet(zone, #tales)
      items[#items + 1] = { kind = "zone", zone = zone, heard = count, total = #tales }
      if openZones[zone] and count > 0 then
        for taleIndex, text in ipairs(tales) do
          items[#items + 1] = { kind = "tale", zone = zone, text = heard[taleIndex] and text or L.JOURNAL_UNHEARD }
        end
      end
    end
  end
  return items
end

-- How many tales there are and how many have been heard, across every zone.
function Journal.totals()
  local heard, total = 0, 0
  for _, region in ipairs(ns.Data and ns.Data.LoreRegions or {}) do
    for _, zone in ipairs(region.zones) do
      local tales = talesOf(zone)
      local _, count = heardSet(zone, #tales)
      heard, total = heard + count, total + #tales
    end
  end
  return heard, total
end

local function createRow(row)
  row.stripe = row:CreateTexture(nil, "BACKGROUND")
  row.stripe:SetAllPoints(row)
  row.text = row:CreateFontString(nil, "OVERLAY")
  row.text:SetJustifyH("LEFT")
  row.text:SetJustifyV("TOP")
  row.count = row:CreateFontString(nil, "OVERLAY")
  row.count:SetJustifyH("RIGHT")
end

local function textOf(item)
  if item.kind == "region" then return L["JOURNAL_REGION_" .. item.key] end
  if item.kind == "zone" then
    return (item.heard > 0 and (openZones[item.zone] and L.GLYPH_OPEN or L.GLYPH_CLOSED) .. " " or "") .. item.zone
  end
  return ns.ScenePage.inert(item.text)
end

local function fontOf(item)
  return item.kind == "region" and "head" or "body"
end

local function renderRow(row, item, index)
  local gap = Theme.metric("gap")
  UI.font(row.text, fontOf(item))
  UI.font(row.count, "small")
  row.stripe:Hide()
  if item.kind == "zone" and index % 2 == 0 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() end
  local left = item.kind == "tale" and INDENT * 2 or (item.kind == "zone" and INDENT or 0)
  row.text:SetWordWrap(item.kind == "tale")
  row.text:ClearAllPoints()
  row.text:SetPoint("TOPLEFT", row, "TOPLEFT", left, -ROW_PAD / 2)
  row.text:SetPoint("RIGHT", row, "RIGHT", -(gap + COUNT_W), 0)
  row.text:SetText(textOf(item))
  local color = "ink"
  if item.kind == "region" then color = "accent"
  elseif item.kind == "zone" and item.heard == 0 then color = "muted"
  elseif item.kind == "tale" and item.text == L.JOURNAL_UNHEARD then color = "muted" end
  row.text:SetTextColor(Theme.color(color))
  row.count:ClearAllPoints()
  row.count:SetPoint("TOPRIGHT", row, "TOPRIGHT", -gap, -ROW_PAD / 2)
  -- Lit once every tale is heard; a zone with no tales has nothing to finish.
  local done = item.kind == "zone" and item.total > 0 and item.heard >= item.total
  row.count:SetTextColor(Theme.color(done and "accent" or "muted"))
  row.count:SetText(item.kind == "zone" and L("JOURNAL_COUNT", item.heard, item.total) or "")
end

local function rowHeight(item, _, width)
  if item.kind ~= "tale" then return Theme.metric("row") + (item.kind == "region" and ROW_PAD or 0) end
  local measure = J.measure
  UI.font(measure, "body")
  measure:SetWidth(math.max(1, width - INDENT * 2 - Theme.metric("gap") - COUNT_W))
  measure:SetText(textOf(item))
  return math.max(Theme.metric("row"), (measure:GetStringHeight() or fontSize(measure)) + ROW_PAD)
end

local function reload()
  if not J.list then return end
  local heard, total = Journal.totals()
  J.summary:setText(L("JOURNAL_SUMMARY", heard, total))
  J.list:setItems(collect())
end

local function onClick(item)
  if item.kind ~= "zone" or item.heard == 0 then return end
  openZones[item.zone] = not openZones[item.zone] or nil
  reload()
end

local function layout()
  local f = J.frame
  local pad, gap, row = Theme.metric("pad"), Theme.metric("gap"), Theme.metric("row")
  J.heading.frame:ClearAllPoints()
  J.heading.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -(pad + (row - J.heading.frame:GetHeight()) / 2))
  J.summary.frame:ClearAllPoints()
  J.summary.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -(pad + (row - J.summary.frame:GetHeight()) / 2))
  J.list.frame:ClearAllPoints()
  J.list.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -(pad + row + gap))
  J.list.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, pad)
end

function Journal.build(parent)
  local f = CreateFrame("Frame", nil, parent)
  J.frame = f
  J.measure = f:CreateFontString(nil, "OVERLAY")
  J.measure:SetWordWrap(true)
  J.measure:Hide()
  J.heading = UI.Label(f, { text = L.JOURNAL_HEADING, font = "head", color = "accent" })
  J.summary = UI.Label(f, { text = "", color = "muted", font = "small" })
  J.list = UI.List(f, { rowHeight = rowHeight, create = createRow, render = renderRow, onClick = onClick,
    empty = L.JOURNAL_EMPTY })
  UI.restyle(layout)
  return f
end

function Journal.show()
  if not J.list then return end
  J.list.top = 1
  reload()
end

function Journal.refresh() reload() end

-- The rows as shown, for tests: { kind, text, zone, count }.
function Journal.rows()
  local out = {}
  for _, item in ipairs(collect()) do
    out[#out + 1] = { kind = item.kind, text = textOf(item), zone = item.zone,
      count = item.kind == "zone" and L("JOURNAL_COUNT", item.heard, item.total) or nil }
  end
  return out
end

-- Open or close a zone's tales, as a click on its row does.
function Journal.toggle(zone)
  for _, item in ipairs(collect()) do
    if item.kind == "zone" and item.zone == zone then onClick(item) return end
  end
end

ns.Bus.on("settings.changed", function(key)
  if key == "loreHeard" and J.frame and J.frame:IsVisible() then reload() end
end)

ns.Window.view("journal", { build = Journal.build, show = Journal.show, refresh = Journal.refresh })

ns.JournalView = Journal
