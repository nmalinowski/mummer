local _, ns = ...

-- ns.UI: what every widget stands on. The restyle registry (repaint on a theme change), pixel
-- snapping, flat fills, theme fonts (the game's own file where the client is not Latin), and the
-- border and background helper.
-- Plain frames and textures only.
local UI = {}
local Theme = ns.Theme

local WHITE = "Interface\\AddOns\\Mummer\\Media\\white"
-- The UI coordinate system is 768 units tall at scale 1, whatever the screen's real height.
local UI_UNITS_TALL = 768

----------------------------------------------------------------------------------------------------
-- Restyle registry
----------------------------------------------------------------------------------------------------

local restylers = {}

-- Run fn now and again on every theme change. An error in one is reported and the rest still run.
function UI.restyle(fn)
  local guarded = ns.Guard.wrap(fn, "UI.restyle")
  restylers[#restylers + 1] = guarded
  guarded()
end

-- How many restyle functions are registered. For the tests: building widgets once and reusing them
-- keeps this still, and a menu reopened or a list refreshed must not make it grow.
function UI.restyleCount()
  return #restylers
end

-- Run every restyle function again. A theme change does it by itself. Nothing else does: pixel
-- snapping (UI.px) depends on a frame's effective scale, so whoever changes the window's scale
-- calls UI.repaint() afterwards, or the edges stay snapped for the old scale.
function UI.repaint()
  for i = 1, #restylers do restylers[i]() end
end

ns.Bus.on("theme.changed", function() UI.repaint() end)

----------------------------------------------------------------------------------------------------
-- Pixels
----------------------------------------------------------------------------------------------------

-- n rounded to a whole number of screen pixels, in the units of frame (UIParent when not given),
-- and never thinner than one pixel unless n is 0. A client that cannot say its screen size gets n back.
function UI.px(n, frame)
  if n == 0 or not GetPhysicalScreenSize then return n end
  local _, physical = GetPhysicalScreenSize()
  frame = frame or UIParent
  local scale = frame and frame.GetEffectiveScale and frame:GetEffectiveScale()
  if type(physical) ~= "number" or physical <= 0 or type(scale) ~= "number" or scale <= 0 then return n end
  local pixel = UI_UNITS_TALL / physical / scale
  local count = math.floor(math.abs(n) / pixel + 0.5)
  if count < 1 then count = 1 end
  if n < 0 then return -count * pixel end
  return count * pixel
end

----------------------------------------------------------------------------------------------------
-- Fills and fonts
----------------------------------------------------------------------------------------------------

-- Paint a texture one flat color.
function UI.fill(texture, r, g, b, a)
  if texture.SetHorizTile then texture:SetHorizTile(false); texture:SetVertTile(false) end
  if texture.SetColorTexture then
    texture:SetColorTexture(r, g, b, a or 1)
    texture:SetVertexColor(1, 1, 1, 1)
  else
    texture:SetTexture(WHITE)
    texture:SetVertexColor(r, g, b, a or 1)
  end
end

-- Paint a texture with a theme color token.
function UI.fillColor(texture, colorKey)
  UI.fill(texture, Theme.color(colorKey))
end

local fontWorks = {}
local probeHost

-- Whether the client can load a font file. Asked once per file, of a fresh font string, since a
-- failed SetFont leaves the old font in place.
local function fontLoads(file)
  local known = fontWorks[file]
  if known ~= nil then return known end
  probeHost = probeHost or CreateFrame("Frame")
  local probe = probeHost:CreateFontString()
  local ok = probe:SetFont(file, 12, "")
  known = ok ~= false and probe:GetFont() ~= nil
  fontWorks[file] = known
  return known
end

local LATIN_FONT = "FONTS\\FRIZQT__.TTF"
local OWN_FONT_LOCALES = { koKR = true, zhCN = true, zhTW = true, ruRU = true }

local function standardFont()
  if type(STANDARD_TEXT_FONT) == "string" and STANDARD_TEXT_FONT ~= "" then return STANDARD_TEXT_FONT end
  return nil
end

-- Whether this client writes in a script the themes' font files do not carry: its locale says so,
-- or its standard font is not the Latin one (a font addon or an unlisted locale changed it).
local function wantsOwnFont()
  local locale = type(GetLocale) == "function" and GetLocale() or nil
  if locale and OWN_FONT_LOCALES[locale] then return true end
  local standard = standardFont()
  return standard ~= nil and standard:gsub("/", "\\"):upper() ~= LATIN_FONT
end

-- The file GameFontNormal is drawn in, or nil.
local function normalFont()
  return GameFontNormal and GameFontNormal.GetFont and (GameFontNormal:GetFont()) or nil
end

-- Give a FontString or EditBox the theme font fontKey ("head", "body", "small").
-- The file is chosen by locale: on a koKR, zhCN, zhTW or ruRU client, or wherever the game's
-- STANDARD_TEXT_FONT is not Fonts\\FRIZQT__.TTF, every token is drawn in the game's own font file
-- (STANDARD_TEXT_FONT, else GameFontNormal's), since a theme's file would load and then show
-- boxes for the letters it lacks. The theme's size and flags are kept. As a second line of
-- defense a theme file the client cannot load at all gives way to GameFontNormal's file.
function UI.font(object, fontKey)
  local file, size, flags = Theme.font(fontKey)
  if wantsOwnFont() then
    file = standardFont() or normalFont() or file
  elseif not fontLoads(file) then
    file = normalFont() or standardFont() or file   -- the one known to be loaded comes first
  end
  object:SetFont(file, size, flags)
end

----------------------------------------------------------------------------------------------------
-- Animation
----------------------------------------------------------------------------------------------------

-- The one motion helper, in the shape the compass already uses: an OnUpdate that gathers elapsed
-- time, eases out over a short run, and is taken off again at the end. Motion is paint only: a
-- widget changes its value first and animates what shows it, never the other way round.

-- Whether the player has asked for no motion. Asked each time, so turning the setting on stops
-- the next animation at once; the saved data may not be there yet early on.
local function reducedMotion()
  if not (ns.Store and ns.Store.settings) then return false end
  local ok, settings = pcall(ns.Store.settings)
  return ok and type(settings) == "table" and settings.reduceMotion and true or false
end

UI.reducedMotion = reducedMotion

-- Ease-out cubic, as the compass eases: fast at first, settling in. t is held inside 0 to 1.
function UI.easeOut(t)
  if t < 0 then t = 0 elseif t > 1 then t = 1 end
  return 1 - (1 - t) ^ 3
end

local animHosts = setmetatable({}, { __mode = "k" })   -- a frame -> its animation host

-- Run step(eased) from 0 to 1 over seconds (a short 0.15 to 0.25 in practice), then done() if
-- given. Reduced motion, a hidden frame, or no time to run means step(1) at once with no
-- OnUpdate left running. A new call for the same frame replaces the run in flight. Returns a
-- function that stops the run where it stands.
function UI.animate(frame, seconds, step, done)
  local host = animHosts[frame]
  if not host then
    host = CreateFrame("Frame", nil, frame)
    animHosts[frame] = host
  end
  host:SetScript("OnUpdate", nil)
  -- Drawn means the frame itself can be seen: the host's own shown flag says nothing here,
  -- since a child stays locally shown under a hidden parent while its OnUpdate never runs.
  local drawn = host:IsShown()
  if frame.IsVisible then drawn = frame:IsVisible() end
  if reducedMotion() or type(seconds) ~= "number" or seconds <= 0 or not drawn then
    step(1)
    if done then done() end
    return function() end
  end
  local elapsed, stopped = 0, false
  host:SetScript("OnUpdate", ns.Guard.wrap(function(_, dt)
    if stopped then return end
    elapsed = elapsed + (dt or 0)
    local t = elapsed / seconds
    if t >= 1 then
      host:SetScript("OnUpdate", nil)
      step(1)
      if done then done() end
    else
      step(UI.easeOut(t))
    end
  end, "UI.animate"))
  return function()
    stopped = true
    host:SetScript("OnUpdate", nil)
  end
end

----------------------------------------------------------------------------------------------------
-- Border and background
----------------------------------------------------------------------------------------------------

local Border = {}
Border.__index = Border

local function fillEdges(border, r, g, b, a)
  UI.fill(border.top, r, g, b, a); UI.fill(border.bottom, r, g, b, a)
  UI.fill(border.left, r, g, b, a); UI.fill(border.right, r, g, b, a)
end

function Border:paint()
  local frame = self.frame
  if self.bg then
    local r, g, b, a = Theme.color(self.bgKey)
    local path = self.texKey and Theme.tex(self.texKey) or false
    if path then
      -- Tiled, not stretched: the wrap modes do it, and the tile setters too where a client has them.
      self.bg:SetTexture(path, "REPEAT", "REPEAT")
      if self.bg.SetHorizTile then self.bg:SetHorizTile(true); self.bg:SetVertTile(true) end
      if Theme.texTint(self.texKey) then self.bg:SetVertexColor(r, g, b, a) else self.bg:SetVertexColor(1, 1, 1, 1) end
    else
      UI.fill(self.bg, r, g, b, a)
    end
  end
  if self.top then
    local edge = UI.px(self.thickness or Theme.metric("edge"), frame)
    fillEdges(self, Theme.color(self.edgeKey))
    self.top:SetHeight(edge); self.bottom:SetHeight(edge)
    self.left:ClearAllPoints()
    self.left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -edge)
    self.left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, edge)
    self.left:SetWidth(edge)
    self.right:ClearAllPoints()
    self.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -edge)
    self.right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, edge)
    self.right:SetWidth(edge)
  end
end

-- Change the color tokens (a hovered or selected state, say) and repaint. A nil key keeps the
-- one in use; a part the border was made without stays absent.
function Border:setColors(edgeColorKey, bgColorKey)
  self.edgeKey = edgeColorKey or self.edgeKey
  self.bgKey = bgColorKey or self.bgKey
  self:paint()
end

-- Change the edges' color token alone: colors only, no sizes or anchors (a hover, a focus).
-- The same token again does nothing.
function Border:tint(edgeColorKey)
  if not self.top or edgeColorKey == self.edgeKey then return end
  self.edgeKey = edgeColorKey
  fillEdges(self, Theme.color(edgeColorKey))
end

-- Draw a background and four edges on frame from plain textures, repainted on a theme change.
-- edgeColorKey: color token of the edges (nil: no edges), thickness from the "edge" metric.
-- bgColorKey: color token of the background (nil: no background).
-- textureKey: texture token for the background; where the theme has a file for it the file is
-- tiled and tinted with the background color, otherwise the background is flat.
-- thickness: the edges' own thickness (a button's hairline); nil follows the theme's "edge" metric.
-- Returns { frame, bg, top, bottom, left, right, paint(), setColors(edgeColorKey, bgColorKey), tint(edgeColorKey) }.
function UI.border(frame, edgeColorKey, bgColorKey, textureKey, thickness)
  local self = setmetatable({ frame = frame, edgeKey = edgeColorKey, bgKey = bgColorKey, texKey = textureKey,
                              thickness = thickness }, Border)
  if bgColorKey then
    self.bg = frame:CreateTexture(nil, "BACKGROUND")
    self.bg:SetAllPoints(frame)
  end
  if edgeColorKey then
    self.top = frame:CreateTexture(nil, "BORDER")
    self.top:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    self.top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
    self.bottom = frame:CreateTexture(nil, "BORDER")
    self.bottom:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
    self.bottom:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    self.left = frame:CreateTexture(nil, "BORDER")
    self.right = frame:CreateTexture(nil, "BORDER")
  end
  UI.restyle(function() self:paint() end)
  return self
end

----------------------------------------------------------------------------------------------------
-- 9-slice rounded surfaces and pills
----------------------------------------------------------------------------------------------------

local ROUND_FILL = "Interface\\AddOns\\Mummer\\Media\\round"
local ROUND_EDGE = "Interface\\AddOns\\Mummer\\Media\\round_edge"
local SLICE = 22 / 64   -- corner fraction of the 64x64 texture (sits cleanly on the straight edge)

local Rounded = {}
Rounded.__index = Rounded

local function anchorPill(parts, frame, r)
  local lft, rgt, mid = parts[1], parts[2], parts[3]
  lft:ClearAllPoints()
  lft:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  lft:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
  lft:SetWidth(r)
  rgt:ClearAllPoints()
  rgt:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  rgt:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  rgt:SetWidth(r)
  mid:ClearAllPoints()
  mid:SetPoint("TOPLEFT", frame, "TOPLEFT", r, 0)
  mid:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -r, 0)
end

local function makePill(frame, texPath, layer, r)
  local s, e = SLICE, 1 - SLICE
  local function piece(u0, u1)
    local t = frame:CreateTexture(nil, layer)
    t:SetTexture(texPath)
    t:SetTexCoord(u0, u1, 0, 1)
    return t
  end
  local parts = { piece(0, s), piece(e, 1), piece(s, e) }
  anchorPill(parts, frame, r)
  return parts
end

local function anchorNine(parts, frame, r)
  local tl, tr, bl, br = parts[1], parts[2], parts[3], parts[4]
  local top, bot, lft, rgt, mid = parts[5], parts[6], parts[7], parts[8], parts[9]
  tl:ClearAllPoints(); tl:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0); tl:SetSize(r, r)
  tr:ClearAllPoints(); tr:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0); tr:SetSize(r, r)
  bl:ClearAllPoints(); bl:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0); bl:SetSize(r, r)
  br:ClearAllPoints(); br:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0); br:SetSize(r, r)

  top:ClearAllPoints(); top:SetPoint("TOPLEFT", frame, "TOPLEFT", r, 0); top:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -r, 0); top:SetHeight(r)
  bot:ClearAllPoints(); bot:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", r, 0); bot:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -r, 0); bot:SetHeight(r)
  lft:ClearAllPoints(); lft:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -r); lft:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, r); lft:SetWidth(r)
  rgt:ClearAllPoints(); rgt:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -r); rgt:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, r); rgt:SetWidth(r)
  if mid then
    mid:ClearAllPoints(); mid:SetPoint("TOPLEFT", frame, "TOPLEFT", r, -r); mid:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -r, r)
  end
end

local function makeNine(frame, texPath, layer, r, skipCenter)
  local parts = {}
  local function piece(u0, u1, v0, v1)
    local t = frame:CreateTexture(nil, layer)
    t:SetTexture(texPath)
    t:SetTexCoord(u0, u1, v0, v1)
    parts[#parts + 1] = t
    return t
  end
  local s, e = SLICE, 1 - SLICE
  piece(0, s, 0, s)   -- 1: tl
  piece(e, 1, 0, s)   -- 2: tr
  piece(0, s, e, 1)   -- 3: bl
  piece(e, 1, e, 1)   -- 4: br
  piece(s, e, 0, s)   -- 5: top
  piece(s, e, e, 1)   -- 6: bot
  piece(0, s, s, e)   -- 7: lft
  piece(e, 1, s, e)   -- 8: rgt
  if not skipCenter then
    piece(s, e, s, e) -- 9: mid
  end
  anchorNine(parts, frame, r)
  return parts
end

local function tintParts(parts, r, g, b, a)
  if not parts then return end
  for i = 1, #parts do parts[i]:SetVertexColor(r, g, b, a or 1) end
end

function Rounded:setFillRGBA(r, g, b, a)
  tintParts(self.fillParts, r, g, b, a)
end

function Rounded:setEdgeRGBA(r, g, b, a)
  tintParts(self.edgeParts, r, g, b, a)
end

function Rounded:setRadius(r)
  if type(r) ~= "number" or r <= 0 or r == self.radius then return end
  self.radius = r
  if self.pill then
    if self.fillParts then anchorPill(self.fillParts, self.frame, r) end
    if self.edgeParts then anchorPill(self.edgeParts, self.frame, r) end
  else
    if self.fillParts then anchorNine(self.fillParts, self.frame, r) end
    if self.edgeParts then anchorNine(self.edgeParts, self.frame, r) end
  end
end

function Rounded:paint()
  if self.fillParts and self.fillKey then
    local r, g, b, a = Theme.color(self.fillKey)
    if self.fillAlpha then a = (a or 1) * self.fillAlpha end
    self:setFillRGBA(r, g, b, a)
  end
  if self.edgeParts and self.edgeKey then
    local r, g, b, a = Theme.color(self.edgeKey)
    if self.edgeAlpha then a = (a or 1) * self.edgeAlpha end
    self:setEdgeRGBA(r, g, b, a)
  end
end

function Rounded:setColors(edgeKey, fillKey)
  if edgeKey ~= nil then self.edgeKey = edgeKey end
  if fillKey ~= nil then self.fillKey = fillKey end
  self:paint()
end

function Rounded:tint(edgeKey)
  if not self.edgeParts or edgeKey == self.edgeKey then return end
  self.edgeKey = edgeKey
  local r, g, b, a = Theme.color(edgeKey)
  if self.edgeAlpha then a = (a or 1) * self.edgeAlpha end
  self:setEdgeRGBA(r, g, b, a)
end

function Rounded:setShown(on)
  on = on and true or false
  self.shown = on
  if self.fillParts then for i = 1, #self.fillParts do self.fillParts[i]:SetShown(on) end end
  if self.edgeParts then for i = 1, #self.edgeParts do self.edgeParts[i]:SetShown(on) end end
end

function Rounded:Show() self:setShown(true) end
function Rounded:Hide() self:setShown(false) end
function Rounded:IsShown() return self.shown and true or false end

-- Draw a 9-slice (or 3-slice when opts.pill is true) rounded background and/or hairline outline
-- directly on frame's draw layers (never a child frame above text). opts: radius (8), pill (false),
-- fill (color key or nil), edge (color key or nil), fillAlpha, edgeAlpha, layer ("BACKGROUND"),
-- edgeLayer ("BORDER"), restyle (true).
function UI.rounded(frame, opts)
  opts = opts or {}
  local r = opts.radius or 8
  local pill = opts.pill and true or false
  local self = setmetatable({
    frame = frame,
    radius = r,
    pill = pill,
    fillKey = opts.fill,
    edgeKey = opts.edge,
    fillAlpha = opts.fillAlpha,
    edgeAlpha = opts.edgeAlpha,
    shown = true,
  }, Rounded)
  if opts.fill then
    if pill then
      self.fillParts = makePill(frame, ROUND_FILL, opts.layer or "BACKGROUND", r)
      self.bg = self.fillParts[3]
    else
      self.fillParts = makeNine(frame, ROUND_FILL, opts.layer or "BACKGROUND", r, false)
      self.bg = self.fillParts[9]
    end
  end
  if opts.edge then
    if pill then
      self.edgeParts = makePill(frame, ROUND_EDGE, opts.edgeLayer or "BORDER", r)
      self.top = self.edgeParts[3]
      self.bottom = self.edgeParts[3]
      self.left = self.edgeParts[1]
      self.right = self.edgeParts[2]
    else
      self.edgeParts = makeNine(frame, ROUND_EDGE, opts.edgeLayer or "BORDER", r, true)
      self.top = self.edgeParts[5]
      self.bottom = self.edgeParts[6]
      self.left = self.edgeParts[7]
      self.right = self.edgeParts[8]
    end
  end
  if opts.restyle ~= false then
    UI.restyle(function() self:paint() end)
  else
    self:paint()
  end
  return self
end

-- A single anti-aliased rounded texture for translucent hover/press washes on buttons and cards.
function UI.roundOverlay(frame)
  local overlay = frame:CreateTexture(nil, "ARTWORK")
  overlay:SetTexture(ROUND_FILL)
  overlay:SetAllPoints(frame)
  overlay:Hide()
  return overlay
end

ns.UI = UI
