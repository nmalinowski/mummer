local _, ns = ...

-- What's new: a short note on the biggest changes of a release, shown once the first time the
-- window opens after an update (an account set up before the release; a new one has nothing to
-- catch up on), and again on /mum news. Built on first use.
local News = {}
local UI = ns.UI
local Theme = ns.Theme
local L = ns.L

-- The release the note describes. Change it, and the NEWS_ lines, with each release that has one.
News.VERSION = "4.0.0"
local ITEMS = { "NEWS_1", "NEWS_2", "NEWS_3", "NEWS_4", "NEWS_5", "NEWS_6" }

local WIDTH = 380
local RAISE = 80   -- the dialog sits this far above the screen's middle

local dialog   -- { frame, title, items = { labels }, foot, done }

local function layout()
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  local inner = WIDTH - 2 * pad
  local y = pad
  local function put(label)
    label:setWidth(inner)
    label.frame:ClearAllPoints()
    label.frame:SetPoint("TOPLEFT", dialog.frame, "TOPLEFT", pad, -y)
    y = y + label.frame:GetHeight() + gap
  end
  put(dialog.title)
  for _, label in ipairs(dialog.items) do put(label) end
  put(dialog.foot)
  y = y + gap
  dialog.done.frame:ClearAllPoints()
  dialog.done.frame:SetPoint("TOPRIGHT", dialog.frame, "TOPRIGHT", -pad, -y)
  dialog.frame:SetSize(WIDTH, y + Theme.metric("row") + pad)
end

local function close()
  ns.Store.setSetting("newsSeen", News.VERSION)
  dialog.frame:Hide()
end

local function build()
  dialog = { items = {} }
  local frame = CreateFrame("Frame", "MummerNews", UIParent)
  dialog.frame = frame
  dialog.border = UI.border(frame, "accent", "bg", "bg")
  frame:SetFrameStrata("DIALOG")
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, RAISE)
  frame:EnableMouse(true)
  if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
  frame:Hide()
  dialog.title = UI.Label(frame, { text = L("NEWS_TITLE", News.VERSION), font = "head", color = "accent", wrap = true })
  for i, key in ipairs(ITEMS) do
    dialog.items[i] = UI.Label(frame, { text = L.NEWS_BULLET .. " " .. L[key], wrap = true })
  end
  dialog.foot = UI.Label(frame, { text = L.NEWS_FOOT, font = "small", color = "muted", wrap = true })
  dialog.done = UI.Button(frame, { text = L.NEWS_DONE, kind = "primary", onClick = close })
  UI.onEscape(frame, close)
  UI.escapePopup(frame, function() ns.Store.setSetting("newsSeen", News.VERSION) end)
  UI.restyle(function() if dialog.frame:IsShown() then layout() end end)
end

function News.open()
  if not ns.Store.ready() then return false end
  if not dialog then build() end
  layout()
  dialog.frame:Show()
  dialog.frame:Raise()
  return true
end

function News.isOpen() return dialog ~= nil and dialog.frame:IsShown() end

function News.parts() return dialog end

-- Once per release, for an account that was already set up; never over the first-run setup.
function News.maybeOpen()
  if not ns.Store.ready() or News.isOpen() then return end
  local settings = ns.Store.settings()
  if not settings.setupDone or settings.newsSeen == News.VERSION then return end
  if ns.Setup and ns.Setup.isOpen() then return end
  News.open()
end

ns.News = News
