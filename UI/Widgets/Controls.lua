local _, ns = ...

-- The menu-redesign widgets: Toggle (a sliding switch), Segmented (a pill of choices) and Card
-- (a selector card with a preview stage). Original code in the house style of Basic.lua: each
-- constructor returns a table with .frame and its methods, repaints on a theme change, and every
-- script the game calls is guarded. Values change at once on a click; the motion that follows
-- (UI.animate, Base.lua) only paints the change, and reduced motion makes it instant.
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard

local DISABLED_ALPHA = 0.4
local HOVER_ALPHA, PRESSED_ALPHA = 0.12, 0.25
local FIT_MAX_WIDTH = 240      -- a toggle fitted to its label stops growing here and truncates
local KNOB_PAD = 2             -- between a toggle's knob and its track, each side
local ANIM = 0.18              -- seconds: the one short run every control here animates over
local DISC = "Interface\\AddOns\\Mummer\\Media\\disc"
local SEG_PAD = 16             -- between a segment's text and its sides

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function textWidth(fontString)
  if fontString.GetUnboundedStringWidth then return fontString:GetUnboundedStringWidth() end
  return fontString:GetStringWidth()
end

local function asText(value)
  return value == nil and "" or tostring(value)
end

-- What Toggle and Card share with the buttons in Basic.lua: hover and press follow the mouse, a
-- click on an enabled widget calls widget:clicked(mouseButton), and disabling drops the hover
-- and dims the frame. (Basic.lua keeps its own copies local to that file; these are this file's.)
local function pressable(widget, opts, label)
  local frame = widget.frame
  widget.enabled, widget.hover, widget.down = true, false, false
  if frame.SetMotionScriptsWhileDisabled then frame:SetMotionScriptsWhileDisabled(true) end
  script(frame, "OnEnter", function() widget.hover = true; widget:paintState() end, label)
  script(frame, "OnLeave", function() widget.hover, widget.down = false, false; widget:paintState() end, label)
  script(frame, "OnMouseDown", function(_, button)
    if button == "LeftButton" and widget.enabled then widget.down = true; widget:paintState() end
  end, label)
  script(frame, "OnMouseUp", function() widget.down = false; widget:paintState() end, label)
  script(frame, "OnHide", function() widget.hover, widget.down = false, false; widget:paintState() end, label)
  script(frame, "OnClick", function(_, button)
    if widget.enabled then widget:clicked(button) end
  end, label)
  if opts.tooltip ~= nil then UI.Tooltip.attach(frame, opts.tooltip) end
end

local function setEnabled(widget, on)
  on = on and true or false
  widget.enabled = on
  if on then widget.frame:Enable() else widget.frame:Disable() end
  if not on then widget.hover, widget.down = false, false end
  widget.frame:SetAlpha(on and 1 or DISABLED_ALPHA)
  widget:paintState()
end

local function newOverlay(frame)
  local overlay = frame:CreateTexture(nil, "ARTWORK")
  overlay:SetAllPoints(frame)
  overlay:Hide()
  return overlay
end

-- The wash over a hovered or pressed widget, as the buttons in Basic.lua wear it.
local function paintOverlay(widget)
  local overlay = widget.overlay
  if not widget.enabled or not (widget.hover or widget.down) then
    overlay:Hide()
    return
  end
  if widget.down then
    local r, g, b = Theme.color("shadow")
    UI.fill(overlay, r, g, b, PRESSED_ALPHA)
  else
    local r, g, b = Theme.color("ink")
    UI.fill(overlay, r, g, b, HOVER_ALPHA)
  end
  overlay:Show()
end

local function newCaption(frame)
  local fs = frame:CreateFontString(nil, "OVERLAY")
  fs:SetWordWrap(false)
  fs:SetJustifyH("CENTER")
  fs:SetJustifyV("MIDDLE")
  return fs
end

----------------------------------------------------------------------------------------------------
-- Toggle
----------------------------------------------------------------------------------------------------

local Toggle = {}
Toggle.__index = Toggle

-- Paint the track and knob for shown (0: off, 1: on, between while the knob slides): the track
-- blends from the theme's toggleOff to its accent, the knob stays white and brightens as it goes.
function Toggle:paintShown()
  local shown = self.shown
  local orr, og, ob, oa = Theme.color("toggleOff")
  local ar, ag, ab = Theme.color("accent")
  UI.fill(self.trackTexture, orr + (ar - orr) * shown, og + (ag - og) * shown,
          ob + (ab - ob) * shown, oa + (0.75 - oa) * shown)
  local knobSize = Theme.metric("toggleH") - 2 * KNOB_PAD
  local travel = Theme.metric("toggleW") - knobSize - 2 * KNOB_PAD
  self.knob:ClearAllPoints()
  self.knob:SetPoint("CENTER", self.track, "LEFT", KNOB_PAD + knobSize / 2 + travel * shown, 0)
  self.knob:SetVertexColor(1, 1, 1, 0.5 + 0.5 * shown)
end

function Toggle:paintState()
  self.trackBorder:tint(self.enabled and self.hover and "accent" or "line")
end

function Toggle:paint()
  local frame, label = self.frame, self.label
  local gap = Theme.metric("gap")
  local trackW, trackH = Theme.metric("toggleW"), Theme.metric("toggleH")
  self.track:SetSize(trackW, trackH)
  local knobSize = trackH - 2 * KNOB_PAD
  self.knob:SetSize(knobSize, knobSize)
  UI.font(label, "body")
  label:SetTextColor(Theme.color("ink"))
  label:SetText(self.text)
  label:ClearAllPoints()
  label:SetPoint("LEFT", self.track, "RIGHT", gap, 0)
  label:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  local width = self.width
  if not width then
    width = trackW + gap + textWidth(label)
    if width > FIT_MAX_WIDTH then width = FIT_MAX_WIDTH end
  end
  frame:SetSize(width, Theme.metric("row"))
  self:paintShown()
  self:paintState()
end

-- Slide the knob to where the value stands. Already there, or already sliding there,
-- nothing runs anew: a refresh that sets the value a toggle already holds (or is sliding
-- to) must not start (or wrap) an animation for it; the run in flight runs on.
function Toggle:slide()
  local to = self.value and 1 or 0
  if self.stopAnim then
    if self.animTo == to then return end   -- already sliding there
    self.stopAnim(); self.stopAnim = nil
  end
  if self.shown == to then self.animTo = nil; self:paintShown() return end
  local from = self.shown
  self.animTo = to
  self.stopAnim = UI.animate(self.frame, ANIM, function(eased)
    self.shown = from + (to - from) * eased
    self:paintShown()
  end, function() self.animTo, self.stopAnim = nil, nil end)
end

function Toggle:clicked()
  self.value = not self.value
  self:slide()
  if self.onChange then self.onChange(self.value, self) end
end

function Toggle:get() return self.value end

-- Set the value from code; onChange is not called. The knob slides to it (at once under
-- reduced motion), as it does for a click. Setting the value it already holds does nothing:
-- a slide already running toward it runs on, and a refresh changes nothing.
function Toggle:set(value)
  value = value and true or false
  if value == self.value then return end
  self.value = value
  self:slide()
end

function Toggle:setLabel(text)
  self.text = asText(text)
  self:paint()
end

function Toggle:setEnabled(on) setEnabled(self, on) end

-- A switch and a label in one button, the redesign's answer to Check: a 40 by 20 track whose
-- knob slides as it switches. opts: label, value (false), onChange(value, widget) (called for
-- a click, not for set), tooltip, width (nil: fitted to the label, up to FIT_MAX_WIDTH).
-- Returns { frame, track, knob, label, get(), set(b), setLabel(s), setEnabled(b) }.
function UI.Toggle(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Toggle)
  self.text = asText(opts.label)
  self.value = opts.value and true or false
  self.shown = self.value and 1 or 0
  self.onChange, self.width = opts.onChange, opts.width
  local frame = CreateFrame("Button", nil, parent)
  self.frame = frame
  self.track = CreateFrame("Frame", nil, frame)   -- takes no mouse: the click lands on the button
  self.track:SetPoint("LEFT", frame, "LEFT", 0, 0)
  self.trackTexture = self.track:CreateTexture(nil, "BACKGROUND")
  self.trackTexture:SetAllPoints(self.track)
  self.trackBorder = UI.border(self.track, "line", nil, nil, 1)
  self.knob = self.track:CreateTexture(nil, "ARTWORK")
  self.knob:SetTexture(DISC)
  self.label = newCaption(frame)
  self.label:SetJustifyH("LEFT")
  pressable(self, opts, "Toggle")
  UI.restyle(function() self:paint() end)
  return self
end

----------------------------------------------------------------------------------------------------
-- Segmented
----------------------------------------------------------------------------------------------------

local Segmented = {}
Segmented.__index = Segmented

local function optionValue(option) return option.value ~= nil and option.value or option[1] end
local function optionText(option) return option.text ~= nil and option.text or option[2] end

function Segmented:paintState()
  for _, segment in ipairs(self.segments) do
    local checked = segment.value == self.value
    segment.label:SetTextColor(Theme.color(segment.disabled and "muted" or checked and "btnInk" or "muted"))
    segment.frame:SetAlpha(segment.disabled and DISABLED_ALPHA or 1)
  end
  self.border:tint(self.enabled and self.hover and "accent" or "line")
end

-- Put the pill behind the checked segment: at x (from the left) and as wide as that segment.
-- Where it was put is kept (pillX, pillW): that is where the next glide starts from, and a
-- pill whose start was thrown away could only snap to its next segment instead of gliding.
function Segmented:placePill()
  for _, segment in ipairs(self.segments) do
    if segment.value == self.value then
      self.pillX, self.pillW = segment.x + 1, segment.width - 2
      self.pill:ClearAllPoints()
      self.pill:SetPoint("TOPLEFT", self.frame, "TOPLEFT", self.pillX, -1)
      self.pill:SetSize(self.pillW, Theme.metric("segH") - 2)
      self.pill:Show()
      return
    end
  end
  self.pillX, self.pillW = nil, nil
  self.pill:Hide()
end

-- Glide the pill to the checked segment.
function Segmented:glide()
  local target
  for _, segment in ipairs(self.segments) do if segment.value == self.value then target = segment end end
  if not target then self.pill:Hide() return end
  local toX, toW = target.x + 1, target.width - 2
  if self.stopAnim then
    if self.animToX == toX and self.animToW == toW then return end   -- already gliding there
    self.stopAnim(); self.stopAnim = nil
  end
  local fromX, fromW = self.pillX, self.pillW
  if fromX == nil or (fromX == toX and fromW == toW) then
    self.animToX, self.animToW = nil, nil
    self.pillX, self.pillW = toX, toW
    self:placePill()
    return
  end
  self.pill:Show()
  self.animToX, self.animToW = toX, toW
  self.stopAnim = UI.animate(self.frame, ANIM, function(eased)
    self.pillX = fromX + (toX - fromX) * eased
    self.pillW = fromW + (toW - fromW) * eased
    self.pill:ClearAllPoints()
    self.pill:SetPoint("TOPLEFT", self.frame, "TOPLEFT", self.pillX, -1)
    self.pill:SetSize(self.pillW, Theme.metric("segH") - 2)
  end, function() self.pillX, self.pillW = toX, toW; self.animToX, self.animToW, self.stopAnim = nil, nil, nil end)
end

function Segmented:paint()
  local height = Theme.metric("segH")
  local x = 0
  for _, segment in ipairs(self.segments) do
    UI.font(segment.label, "body")
    segment.label:SetText(segment.text)
    if self.width then
      segment.width = self.width / #self.segments
    else
      segment.width = textWidth(segment.label) + 2 * SEG_PAD
    end
    segment.x = x
    segment.frame:ClearAllPoints()
    segment.frame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x, 0)
    segment.frame:SetSize(segment.width, height)
    segment.label:SetPoint("LEFT", segment.frame, "LEFT", 0, 0)
    segment.label:SetPoint("RIGHT", segment.frame, "RIGHT", 0, 0)
    x = x + segment.width
  end
  self.frame:SetSize(self.width or x, height)
  self:placePill()   -- sizes may have changed with the theme: settle where they stand now
  self:paintState()
end

function Segmented:get() return self.value end

-- Set the choice from code; onChange is not called. The pill glides to it. Setting the
-- choice it already holds does nothing, as with Toggle: a glide running toward it runs on.
function Segmented:set(value)
  if value == self.value then self:paintState() return end
  self.value = value
  self:glide()
  self:paintState()
end

-- A segment button, made once and kept in the pool for whichever choice it shows next: the
-- game never frees a frame, so new choices never mean new buttons. The scripts read the
-- segment's fields as they stand, so a later setOptions can give the button a new choice.
local function newSegment(widget)
  local segment = {}
  local button = CreateFrame("Button", nil, widget.frame)
  segment.frame = button
  segment.label = newCaption(button)
  script(button, "OnClick", function()
    if not widget.enabled or segment.disabled or segment.value == widget.value then return end
    widget.value = segment.value
    widget:glide()
    widget:paintState()
    if widget.onChange then widget.onChange(segment.value, widget) end
  end, "Segmented.pick")
  script(button, "OnEnter", function()
    widget.hover = true
    if not segment.disabled then segment.label:SetTextColor(Theme.color(segment.value == widget.value and "btnInk" or "ink")) end
  end, "Segmented.hover")
  script(button, "OnLeave", function() widget.hover = false; widget:paintState() end, "Segmented.hover")
  return segment
end

-- Replace the choices. The choice is kept when it is still among them, else the first stands.
-- Buttons beyond the new choices wait hidden in the pool for the next wider set.
function Segmented:setOptions(options)
  self.options = options or {}
  self.segments = {}
  local kept = false
  for i, option in ipairs(self.options) do
    local value = optionValue(option)
    if value == self.value then kept = true end
    if not self.pool[i] then self.pool[i] = newSegment(self) end
    local segment = self.pool[i]
    segment.value, segment.text = value, asText(optionText(option))
    segment.disabled = option.disabled and true or false
    UI.Tooltip.attach(segment.frame, option.tooltip)
    segment.frame:Show()
    self.segments[i] = segment
  end
  for i = #self.options + 1, #self.pool do self.pool[i].frame:Hide() end
  if not kept then self.value = self.segments[1] and self.segments[1].value or nil end
  self:paint()
end

function Segmented:setEnabled(on)
  on = on and true or false
  self.enabled = on
  if not on then self.hover = false end
  self.frame:SetAlpha(on and 1 or DISABLED_ALPHA)
  self:paintState()
end

-- A pill of choices, one checked: the settings-row answer to a dropdown of a few steps.
-- opts: options ({ { value, text, disabled, tooltip }, ... }; the { value, text } pair form
-- Dropdown takes works too), value (the first option's), onChange(value, widget) (a pick, not
-- set), width (nil: fitted to the texts; given, it is split evenly), tooltip (the whole pill).
-- Returns { frame, pill, segments, get(), set(v), setOptions(options), setEnabled(b) }.
function UI.Segmented(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Segmented)
  self.onChange, self.width = opts.onChange, opts.width
  self.enabled, self.hover = true, false
  self.segments, self.pool = {}, {}
  local frame = CreateFrame("Frame", nil, parent)
  self.frame = frame
  self.border = UI.border(frame, "line", "segBg", nil, 1)
  self.pill = frame:CreateTexture(nil, "ARTWORK")
  UI.restyle(function()
    UI.fillColor(self.pill, "accent")
    self:paint()
  end)
  if opts.tooltip ~= nil then UI.Tooltip.attach(frame, opts.tooltip) end
  self:setOptions(opts.options)
  if opts.value ~= nil then self.value = opts.value; self:placePill(); self:paintState() end
  return self
end

----------------------------------------------------------------------------------------------------
-- Card
----------------------------------------------------------------------------------------------------

local Card = {}
Card.__index = Card

function Card:paintState()
  paintOverlay(self)
  self.border:setColors(self.selected and "accent" or (self.enabled and self.hover and "accent" or "line"),
                        self.selected and "sel" or "page")
  self.titleText:SetTextColor(Theme.color(self.selected and "selInk" or "ink"))
  self.captionText:SetTextColor(Theme.color(self.selected and "selInk" or "muted"))
  self.bar:SetAlpha(self.selected and 1 or 0)
end

function Card:paint()
  local frame = self.frame
  local gap = Theme.metric("gap")
  local width = self.width or Theme.metric("cardW")
  local height = self.height or Theme.metric("cardH")
  local stageH = self.stageHeight or Theme.metric("cardStage")
  frame:SetSize(width, height)
  self.stage:ClearAllPoints()
  self.stage:SetPoint("TOPLEFT", frame, "TOPLEFT", gap, -gap)
  self.stage:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -gap, -gap)
  self.stage:SetHeight(stageH)
  self.bar:ClearAllPoints()
  self.bar:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  self.bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  self.bar:SetHeight(UI.px(2, frame))
  self.titleText:ClearAllPoints()
  self.titleText:SetPoint("TOPLEFT", self.stage, "BOTTOMLEFT", 0, -gap)
  self.titleText:SetPoint("TOPRIGHT", self.stage, "BOTTOMRIGHT", 0, -gap)
  UI.font(self.titleText, "body")
  self.titleText:SetJustifyV("TOP")
  self.titleText:SetText(self.title)
  self.captionText:ClearAllPoints()
  self.captionText:SetPoint("TOPLEFT", self.titleText, "BOTTOMLEFT", 0, -2)
  self.captionText:SetPoint("TOPRIGHT", self.titleText, "BOTTOMRIGHT", 0, -2)
  UI.font(self.captionText, "small")
  self.captionText:SetJustifyV("TOP")
  self.captionText:SetText(self.caption)
  self:paintState()
end

function Card:clicked()
  if self.onClick then self.onClick(self) end
end

function Card:get() return self.selected end

-- Mark the card chosen or not. The accent bar and ring fade to it over the one short run (at
-- once under reduced motion); a caller picking one card of a set unpicks the others itself.
function Card:setSelected(on)
  on = on and true or false
  if on == self.selected then return end
  self.selected = on
  if self.stopAnim then self.stopAnim() end
  local from = self.bar:GetAlpha()
  local to = on and 1 or 0
  self.border:setColors(on and "accent" or "line", on and "sel" or "page")
  -- Settle every other color first and put the bar back at from: the run then takes the bar
  -- to its end, and when the run is instant (reduced motion, a hidden card) its last step is
  -- the last word, so the bar cannot be left at the old strength behind it.
  self:paintState()
  self.bar:SetAlpha(from)
  self.stopAnim = UI.animate(self.frame, ANIM, function(eased)
    self.bar:SetAlpha(from + (to - from) * eased)
  end, function() self:paintState() end)
end

-- set() in the shape of the other widgets: the same as setSelected.
function Card:set(on) self:setSelected(on) end

function Card:setTitle(text)
  self.title = asText(text)
  self.titleText:SetText(self.title)
end

function Card:setCaption(text)
  self.caption = asText(text)
  self.captionText:SetText(self.caption)
end

function Card:setEnabled(on) setEnabled(self, on) end

-- A selector card: a preview stage on top, a title and a caption under it, an accent bar and
-- ring on the chosen one and grey on the rest. opts: title, caption, selected (false),
-- onClick(widget) (the caller marks the pick with setSelected), tooltip, width, height,
-- stageHeight (the theme's card metrics), stage (a function(stageFrame, widget) called once
-- to draw the preview into the stage).
-- Returns { frame, stage, titleText, captionText, get(), set(b), setSelected(b),
-- setTitle(s), setCaption(s), setEnabled(b) }.
function UI.Card(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Card)
  self.title, self.caption = asText(opts.title), asText(opts.caption)
  self.selected = opts.selected and true or false
  self.onClick = opts.onClick
  self.width, self.height, self.stageHeight = opts.width, opts.height, opts.stageHeight
  local frame = CreateFrame("Button", nil, parent)
  self.frame = frame
  self.border = UI.border(frame, "line", "page", nil, 1)
  self.stage = CreateFrame("Frame", nil, frame)   -- takes no mouse: the click lands on the card
  self.stageBorder = UI.border(self.stage, "line", "stripe", nil, 1)
  self.bar = frame:CreateTexture(nil, "ARTWORK")
  UI.restyle(function() UI.fillColor(self.bar, "accent") end)
  self.overlay = newOverlay(frame)
  self.titleText = frame:CreateFontString(nil, "OVERLAY")
  self.titleText:SetWordWrap(false)
  self.titleText:SetJustifyH("LEFT")
  self.captionText = frame:CreateFontString(nil, "OVERLAY")
  self.captionText:SetWordWrap(true)
  self.captionText:SetJustifyH("LEFT")
  pressable(self, opts, "Card")
  UI.restyle(function() self:paint() end)
  if type(opts.stage) == "function" then opts.stage(self.stage, self) end
  return self
end

----------------------------------------------------------------------------------------------------
-- Badge
----------------------------------------------------------------------------------------------------

local Badge = {}
Badge.__index = Badge

local BADGE_PAD_X = 6
local BADGE_H = 18
local BADGE_DOT = 6

local TONE_BG = { muted = "badgeBg", accent = "sel", ok = "sel", danger = "badgeBg" }
local TONE_FG = { muted = "muted", accent = "selInk", ok = "ok", danger = "danger" }
local TONE_EDGE = { muted = "line", accent = "accent", ok = "ok", danger = "danger" }

function Badge:paint()
  local tone = TONE_BG[self.tone] and self.tone or "muted"
  self.border:setColors(TONE_EDGE[tone], TONE_BG[tone])
  UI.font(self.label, "small")
  self.label:SetText(self.text)
  self.label:SetTextColor(Theme.color(TONE_FG[tone]))
  local left = BADGE_PAD_X
  if self.dot then
    self.dot:SetShown(self.showDot)
    if self.showDot then
      UI.fillColor(self.dot, TONE_FG[tone])
      self.dot:ClearAllPoints()
      self.dot:SetPoint("LEFT", self.frame, "LEFT", BADGE_PAD_X, 0)
      left = BADGE_PAD_X + BADGE_DOT + 4
    end
  end
  self.label:ClearAllPoints()
  self.label:SetPoint("LEFT", self.frame, "LEFT", left, 0)
  local w = left + textWidth(self.label) + BADGE_PAD_X
  self.frame:SetSize(math.max(self.minWidth or 20, w), self.height or BADGE_H)
end

function Badge:setText(text)
  self.text = asText(text)
  self:paint()
end

function Badge:setTone(tone)
  self.tone = tone or "muted"
  self:paint()
end

-- A compact pill badge with optional leading status dot.
-- opts: text, tone ("muted"|"accent"|"ok"|"danger"), dot (bool), height, minWidth.
function UI.Badge(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Badge)
  self.text = asText(opts.text)
  self.tone = opts.tone or "muted"
  self.showDot = opts.dot and true or false
  self.height, self.minWidth = opts.height, opts.minWidth
  local frame = CreateFrame("Frame", nil, parent)
  self.frame = frame
  self.border = UI.border(frame, "line", "badgeBg", nil, 1)
  if self.showDot then
    self.dot = frame:CreateTexture(nil, "ARTWORK")
    self.dot:SetTexture(DISC)
    self.dot:SetSize(BADGE_DOT, BADGE_DOT)
  end
  self.label = frame:CreateFontString(nil, "OVERLAY")
  self.label:SetWordWrap(false)
  self.label:SetJustifyH("LEFT")
  UI.restyle(function() self:paint() end)
  return self
end

----------------------------------------------------------------------------------------------------
-- Surface
----------------------------------------------------------------------------------------------------

local Surface = {}
Surface.__index = Surface

function Surface:paint()
  local pad = self.pad or Theme.metric("pad")
  self.border:setColors(self.accentEdge and "accent" or "line", "cardBg")
  local top = pad
  if self.titleText then
    UI.font(self.titleText, self.titleFont or "body")
    self.titleText:SetTextColor(Theme.color("ink"))
    self.titleText:SetText(self.title)
    self.titleText:ClearAllPoints()
    self.titleText:SetPoint("TOPLEFT", self.frame, "TOPLEFT", pad, -top)
    self.titleText:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -pad, -top)
    self.titleText:SetShown(self.title ~= "")
    if self.title ~= "" then top = top + (self.titleText:GetStringHeight() > 0 and self.titleText:GetStringHeight() or 14) + 2 end
  end
  if self.subtitleText then
    UI.font(self.subtitleText, "small")
    self.subtitleText:SetTextColor(Theme.color("muted"))
    self.subtitleText:SetText(self.subtitle)
    self.subtitleText:ClearAllPoints()
    self.subtitleText:SetPoint("TOPLEFT", self.frame, "TOPLEFT", pad, -top)
    self.subtitleText:SetPoint("TOPRIGHT", self.frame, "TOPRIGHT", -pad, -top)
    self.subtitleText:SetShown(self.subtitle ~= "")
    if self.subtitle ~= "" then top = top + (self.subtitleText:GetStringHeight() > 0 and self.subtitleText:GetStringHeight() or 12) + Theme.metric("gap") end
  end
  self.body:ClearAllPoints()
  self.body:SetPoint("TOPLEFT", self.frame, "TOPLEFT", pad, -top)
  self.body:SetPoint("BOTTOMRIGHT", self.frame, "BOTTOMRIGHT", -pad, pad)
  self.headerHeight = top
end

function Surface:setTitle(text)
  self.title = asText(text)
  self:paint()
end

function Surface:setSubtitle(text)
  self.subtitle = asText(text)
  self:paint()
end

function Surface:setHeight(h)
  self.frame:SetHeight(h)
end

-- A styled surface card with hairline border, cardBg fill, optional title/subtitle, and an inset
-- body frame. opts: title, subtitle, titleFont ("body"), pad, accentEdge (bool).
function UI.Surface(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, Surface)
  self.title = asText(opts.title)
  self.subtitle = asText(opts.subtitle)
  self.titleFont = opts.titleFont
  self.pad = opts.pad
  self.accentEdge = opts.accentEdge and true or false
  local frame = CreateFrame("Frame", nil, parent)
  self.frame = frame
  self.border = UI.border(frame, "line", "cardBg", nil, 1)
  if opts.title ~= nil then
    self.titleText = frame:CreateFontString(nil, "OVERLAY")
    self.titleText:SetWordWrap(false)
    self.titleText:SetJustifyH("LEFT")
  end
  if opts.subtitle ~= nil then
    self.subtitleText = frame:CreateFontString(nil, "OVERLAY")
    self.subtitleText:SetWordWrap(true)
    self.subtitleText:SetJustifyH("LEFT")
  end
  self.body = CreateFrame("Frame", nil, frame)
  UI.restyle(function() self:paint() end)
  return self
end
