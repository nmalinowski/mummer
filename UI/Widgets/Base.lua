local _, ns = ...

-- ns.UI: what every widget stands on. The restyle registry (repaint on a theme change), pixel
-- snapping, flat fills, theme fonts with a fallback, and the border and background helper.
-- Plain frames and textures only. Lua 5.1 only.
local UI = {}
local Theme = ns.Theme

local WHITE = "Interface\\AddOns\\Mummer\\Media\\white"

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

ns.Bus.on("theme.changed", function()
  for i = 1, #restylers do restylers[i]() end
end)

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
  local pixel = 768 / physical / scale
  local count = math.floor(math.abs(n) / pixel + 0.5)
  if count < 1 then count = 1 end
  if n < 0 then return -count * pixel end
  return count * pixel
end

----------------------------------------------------------------------------------------------------
-- Fills and fonts
----------------------------------------------------------------------------------------------------

-- Paint a texture one flat colour.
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

-- Paint a texture with a theme colour token.
function UI.fillColor(texture, colorKey)
  UI.fill(texture, Theme.color(colorKey))
end

local fontWorks = {}
local probeHost

-- Whether the client can load a font file: asked once per file of a font string made for the
-- question, since a failed SetFont leaves an old font in place.
local function usable(file)
  local known = fontWorks[file]
  if known ~= nil then return known end
  probeHost = probeHost or CreateFrame("Frame")
  local probe = probeHost:CreateFontString()
  local ok = probe:SetFont(file, 12, "")
  known = ok ~= false and probe:GetFont() ~= nil
  fontWorks[file] = known
  return known
end

-- Give a FontString or EditBox the theme font fontKey ("head", "body", "small"). Where the
-- client cannot load the theme's file (a locale whose fonts differ), the font of GameFontNormal
-- is used at the theme's size.
function UI.font(object, fontKey)
  local file, size, flags = Theme.font(fontKey)
  if not usable(file) then
    local fallback = GameFontNormal and GameFontNormal:GetFont()
    file = fallback or STANDARD_TEXT_FONT or file
  end
  object:SetFont(file, size, flags)
end

----------------------------------------------------------------------------------------------------
-- Border and background
----------------------------------------------------------------------------------------------------

local Border = {}
Border.__index = Border

function Border:paint()
  local frame = self.frame
  if self.bg then
    local r, g, b, a = Theme.color(self.bgKey)
    local path, tint = false, false
    if self.texKey then path, tint = Theme.tex(self.texKey) end
    if path then
      self.bg:SetTexture(path)
      if self.bg.SetHorizTile then self.bg:SetHorizTile(true); self.bg:SetVertTile(true) end
      if tint then self.bg:SetVertexColor(r, g, b, a) else self.bg:SetVertexColor(1, 1, 1, 1) end
    else
      UI.fill(self.bg, r, g, b, a)
    end
  end
  if self.top then
    local e = UI.px(self.thickness or Theme.metric("edge"), frame)
    local r, g, b, a = Theme.color(self.edgeKey)
    UI.fill(self.top, r, g, b, a); UI.fill(self.bottom, r, g, b, a)
    UI.fill(self.left, r, g, b, a); UI.fill(self.right, r, g, b, a)
    self.top:SetHeight(e); self.bottom:SetHeight(e)
    self.left:ClearAllPoints()
    self.left:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -e)
    self.left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, e)
    self.left:SetWidth(e)
    self.right:ClearAllPoints()
    self.right:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, -e)
    self.right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, e)
    self.right:SetWidth(e)
  end
end

-- Change the colour tokens (a hovered or selected state, say) and repaint. A nil key keeps the
-- one in use; a part the border was made without stays absent.
function Border:setColors(edgeColorKey, bgColorKey)
  self.edgeKey = edgeColorKey or self.edgeKey
  self.bgKey = bgColorKey or self.bgKey
  self:paint()
end

-- Draw a background and four edges on frame from plain textures, repainted on a theme change.
-- edgeColorKey: colour token of the edges (nil: no edges), thickness from the "edge" metric.
-- bgColorKey: colour token of the background (nil: no background).
-- textureKey: texture token for the background; where the theme has a file for it the file is
-- tiled and tinted with the background colour, otherwise the background is flat.
-- thickness: the edges' own thickness (a button's hairline); nil follows the theme's "edge" metric.
-- Returns { frame, bg, top, bottom, left, right, paint(), setColors(edgeColorKey, bgColorKey) }.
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

ns.UI = UI
