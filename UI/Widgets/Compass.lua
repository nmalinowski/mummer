local _, ns = ...
local UI, Theme = ns.UI, ns.Theme
local Compass = {}
Compass.__index = Compass

local MEDIA = "Interface\\AddOns\\Mummer\\Media\\"
local STEP = math.pi / 4
local TURN, RIPPLE = 0.13, 0.28

local function texture(parent, path, layer, level, size)
  local t = parent:CreateTexture(nil, layer, nil, level)
  t:SetTexture(MEDIA .. path)
  t:SetSize(size, size)
  t:SetPoint("CENTER", parent, "CENTER", 0, 0)
  return t
end

local function orbit(t, parent, angle, radius)
  t:SetPoint("CENTER", parent, "CENTER", math.sin(angle) * radius, math.cos(angle) * radius)
end

function Compass:paint()
  self.disc:SetVertexColor(Theme.color("side"))
  self.rim:SetVertexColor(Theme.color("line"))
  self.inner:SetVertexColor(Theme.color("accent"))
  self.pulse:SetVertexColor(Theme.color("accent"))
  self.light:SetVertexColor(Theme.color("accent"))
  self.pin:SetVertexColor(Theme.color("accent"))
  for _, node in ipairs(self.nodes) do
    node:SetVertexColor(Theme.color(node.filled and "accent" or "line"))
    node:SetAlpha(node.filled and 1 or 0.65)
  end
end

function Compass:layout(radius)
  self.radius = radius
  self.track = self.mini and radius or radius - 42
  local diameter = radius * 2
  self.disc:SetSize(diameter * 256 / 252, diameter * 256 / 252)
  self.rim:SetSize(diameter * 256 / 240, diameter * 256 / 240)
  local inner = self.mini and diameter * 0.64 or self.track * 2 * 256 / 240
  self.inner:SetSize(inner, inner)
  if self.active then self:focus(self.active, true) end
  for i, node in ipairs(self.nodes) do
    orbit(node, self.frame, (i - 1) * STEP, self.track)
  end
  for i, bead in ipairs(self.beads) do
    orbit(bead, self.frame, (i - 0.5) * STEP / 4, radius * 0.85)
  end
end

function Compass:populate(page)
  for i, node in ipairs(self.nodes) do node.filled = type(page and page[i]) == "table" end
  self:paint()
end

-- Only textures move. The editor's drop targets and the live wheel's sectors never shift.
local function update(f, elapsed)
  local self = f.art
  self.turn = math.min(1, self.turn + elapsed / TURN)
  self.phase = math.min(1, self.phase + elapsed / RIPPLE)
  local t = 1 - (1 - self.turn) ^ 3
  self.angle = self.from + (self.to - self.from) * t
  local r = self.track
  orbit(self.pin, f, self.angle, r)
  orbit(self.light, f, self.angle, r)
  self.light:SetAlpha(0.34 + 0.25 * (1 - t))
  local phase = self.phase
  if phase < 1 then
    local size = self.radius * (1 + 1.1 * (1 - (1 - phase) ^ 2))
    self.pulse:SetSize(size, size)
    self.pulse:SetAlpha((1 - phase) * 0.65)
  end
  self.pulse:SetShown(phase < 1)
  if phase == 1 and self.turn == 1 then f:SetScript("OnUpdate", nil) end
end

local animate = ns.Guard.wrap(update, "Compass.motion")

function Compass:focus(index, ripple)
  local reduced = ns.Store.settings().reduceMotion
  if index == self.active and not ripple and (not reduced or (self.turn == 1 and self.phase == 1)) then return end
  self.active = index
  self.from = self.angle
  -- Take the short way around the seam between the last and first slots.
  local target = index and (index - 1) * STEP or self.angle
  self.to = self.angle + (target - self.angle + math.pi) % (2 * math.pi) - math.pi
  self.turn = (reduced or not index or ripple) and 1 or 0
  if reduced then self.phase = 1 elseif ripple then self.phase = 0 end
  self.pin:SetShown(index ~= nil)
  self.light:SetShown(index ~= nil)
  update(self.frame, 0)
  if self.phase < 1 or self.turn < 1 then self.frame:SetScript("OnUpdate", animate) end
end

function UI.Compass(parent, radius, mini)
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetAllPoints(parent)
  local self = setmetatable({ frame = frame, nodes = {}, beads = {}, mini = mini,
    phase = 1, turn = 1, angle = 0 }, Compass)
  frame.art = self
  self.disc = texture(frame, "disc", "BACKGROUND", -8, 1)
  self.disc:SetAlpha(0.92)
  self.rim = texture(frame, "ring", "BACKGROUND", -5, 1)
  self.inner = texture(frame, "ring", "BACKGROUND", -4, 1)
  self.inner:SetAlpha(0.28)
  for i = 1, 8 do self.nodes[i] = texture(frame, "disc", "ARTWORK", 0, mini and 9 or 6) end
  if not mini then
    for i = 1, 32 do
      self.beads[i] = texture(frame, "disc", "BORDER", 0, 2.5)
    end
  end
  self.pulse = texture(frame, "ring", "BORDER", 1, 1)
  self.light = texture(frame, "glow", "BORDER", 2, 74)
  self.pin = texture(frame, "disc", "ARTWORK", 1, 10)
  self.pin:Hide(); self.light:Hide(); self.pulse:Hide()
  self:layout(radius)
  UI.restyle(function()
    self:paint()
    for _, bead in ipairs(self.beads) do bead:SetVertexColor(Theme.color("line")) end
  end)
  frame:SetScript("OnHide", ns.Guard.wrap(function()
    frame:SetScript("OnUpdate", nil)
    self.active, self.phase = nil, 1
    self.pin:Hide(); self.light:Hide(); self.pulse:Hide()
  end, "Compass.hide"))
  return self
end
