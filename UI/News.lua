local _, ns = ...

-- What's new: a short note on the biggest changes of a release, shown once the first time the
-- window opens after an update (an account set up before the release; a new one has nothing to
-- catch up on), and again on /mum news. Built on first use. Lua 5.1 only.
local News = {}
local UI = ns.UI
local Theme = ns.Theme
local L = ns.L

-- The release the note describes. Change it, and the NEWS_ lines, with each release that has one.
News.VERSION = "2.4.0"
local ITEMS = { "NEWS_1", "NEWS_2", "NEWS_3", "NEWS_4", "NEWS_5", "NEWS_6" }

local WIDTH = 380

local d   -- { frame, title, items = { labels }, done }

local function layout()
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  local inner = WIDTH - 2 * pad
  local y = pad
  local function put(label)
    label:setWidth(inner)
    label.frame:ClearAllPoints()
    label.frame:SetPoint("TOPLEFT", d.frame, "TOPLEFT", pad, -y)
    y = y + label.frame:GetHeight() + gap
  end
  put(d.title)
  for _, label in ipairs(d.items) do put(label) end
  put(d.foot)
  y = y + gap
  d.done.frame:ClearAllPoints()
  d.done.frame:SetPoint("TOPRIGHT", d.frame, "TOPRIGHT", -pad, -y)
  d.frame:SetSize(WIDTH, y + Theme.metric("row") + pad)
end

local function close()
  ns.Store.setSetting("newsSeen", News.VERSION)
  d.frame:Hide()
end

local function build()
  d = { items = {} }
  local f = CreateFrame("Frame", "MummerNews", UIParent)
  d.frame = f
  d.border = UI.border(f, "accent", "bg", "bg")
  f:SetFrameStrata("DIALOG")
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
  f:EnableMouse(true)
  if f.SetClampedToScreen then f:SetClampedToScreen(true) end
  f:Hide()
  d.title = UI.Label(f, { text = L("NEWS_TITLE", News.VERSION), font = "head", color = "accent", wrap = true })
  for i, key in ipairs(ITEMS) do d.items[i] = UI.Label(f, { text = L.NEWS_BULLET .. " " .. L[key], wrap = true }) end
  d.foot = UI.Label(f, { text = L.NEWS_FOOT, font = "small", color = "muted", wrap = true })
  d.done = UI.Button(f, { text = L.NEWS_DONE, kind = "primary", onClick = close })
  UI.onEscape(f, close)
  UI.restyle(function() if d.frame:IsShown() then layout() end end)
end

function News.open()
  if not ns.Store.ready() then return false end
  if not d then build() end
  layout()
  d.frame:Show()
  d.frame:Raise()
  return true
end

function News.isOpen() return d ~= nil and d.frame:IsShown() end

function News.parts() return d end

-- Once per release, for an account that was already set up; never over the first-run setup.
function News.maybeOpen()
  if not ns.Store.ready() or News.isOpen() then return end
  local s = ns.Store.settings()
  if not s.setupDone or s.newsSeen == News.VERSION then return end
  if ns.Setup and ns.Setup.isOpen() then return end
  News.open()
end

ns.News = News
