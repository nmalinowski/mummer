-- Frame model for the tests: what a frame, texture or font string would be on screen, worked out
-- from SetPoint and SetSize as the game does, with visibility, scripts and text. Returns a table:
-- adopt() turns a mocked frame into a modelled one, install() makes the globals (UIParent, the font
-- objects), and helpers holds the functions the harness hands to the tests.
--
-- Rules that differ from a guess, each as the game has it:
--   * Geometry is in screen units, bottom-left origin, y up; UIParent is 1024 x 768.
--   * A region with no anchors, or with an axis neither anchored twice nor sized, has no rect.
--   * SetPoint(point) anchors to the parent; SetPoint(point, nil, relPoint) anchors to the screen.
--   * A FontString with no font raises on SetText. Its size is its text's: half the font size for
--     each character, one font size (plus spacing) for each line, wrapped at spaces inside its width.
--   * SetScript raises for a script the frame type does not have (OnClick on a plain Frame).
--   * EditBox:SetMaxBytes(n) lets n - 1 bytes in.
--   * GameTooltip shows only with an owner and at least one line; SetOwner empties it and Hide
--     releases the owner.
--   * SetNonSpaceWrap(true) splits a word wider than the width at the width; without it the word
--     stays whole and sticks out.
--   * OnSizeChanged runs when a frame's resolved size changes for any reason the model sees: its own
--     SetSize, or a SetSize, SetPoint, SetAllPoints, SetScale or SetParent of any frame it hangs
--     from. It is checked after each such call on a frame (not on a texture or font string), so a
--     layout done in steps can run it for a size in between. Moving is not resizing.
--   * OnUpdate runs only from tick(seconds) (advance is the same call), once, on each visible frame.
--   * A ScrollFrame clips its scroll child and a frame with SetClipsChildren(true) all its children:
--     what lies wholly outside is not visible() and cannot be clicked or typed into, though the
--     game's own IsVisible() still says true.
--   * A click needs a mouse-enabled frame. A Button, EditBox or Slider is one from the start; a
--     plain Frame only after EnableMouse(true), whatever scripts it has. A mouse-enabled frame with
--     no click script between the thing clicked and the frame listening swallows the click.
--   * EnableMouseMotion(true) makes a frame hear OnEnter and OnLeave without taking clicks; with
--     MOCK.noMouseMotion the client has no such call (nor IsMouseMotionEnabled and the like).
--   * A multi-line EditBox is as tall as its text (wrapped in its width), at least one line.
--   * A key goes to the edit box with the focus, else to the keyboard-enabled frames from the top
--     strata down, stopping at the first that has not said SetPropagateKeyboardInput(true).
--   * CreateFrame with a template raises (the addon uses none) unless MOCK.allowTemplates is set.
--   * A player's click runs a Button's OnClick only for a mouse button RegisterForClicks named
--     ("LeftButtonUp" until it is called; "AnyUp" for all). Button:Click() from code is not filtered.
--   * StartMoving and StartSizing (from BOTTOMRIGHT only) follow the mouse on each frame of the
--     game (tick, drag) and on StopMovingOrSizing; afterwards the frame is held by its TOPLEFT to
--     the screen. A clamped frame stays on the screen while moved; sizing keeps to SetResizeBounds.
--   * Escape that no keyboard frame keeps hides the shown frames named in UISpecialFrames; when
--     there are none, the game menu would open (MOCK.gameMenu counts it).
--   * A drag (drag()) on a frame RegisterForDrag("LeftButton") made runs OnDragStart and OnDragStop
--     and no OnClick; on any other Button it ends in an OnClick only when let go of over the button.
--   * A box full to SetMaxBytes refuses more: typed characters and an Insert go in only as far as
--     there is room, and what is there already is never cut.
--
-- Throughout, o is any region (frame, texture or font string), and l, b, w, h are a rect's left,
-- bottom, width and height.
local F = { helpers = {} }
local MOCK
local SCREEN_W, SCREEN_H = 1024, 768
local focus   -- the EditBox with the keyboard focus
local watchers = {}   -- frames with an OnSizeChanged script
local EPS = 0.0001
local CHAR_WIDTH = 0.5   -- a character is half the font size wide

local POINTS = {
  TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 },
  LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, RIGHT = { 1, 0.5 },
  BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 },
}

local FRAME_SCRIPTS = {}
for name in ("OnShow OnHide OnUpdate OnEvent OnEnter OnLeave OnMouseDown OnMouseUp OnMouseWheel OnDragStart "
    .. "OnDragStop OnReceiveDrag OnSizeChanged OnKeyDown OnKeyUp OnChar OnLoad OnAttributeChanged OnEnable "
    .. "OnDisable OnHyperlinkClick OnHyperlinkEnter OnHyperlinkLeave"):gmatch("%S+") do FRAME_SCRIPTS[name] = true end
local TYPE_SCRIPTS = {
  Frame = {},
  Button = { OnClick = true, OnDoubleClick = true, PreClick = true, PostClick = true },
  EditBox = { OnTextChanged = true, OnEnterPressed = true, OnEscapePressed = true, OnTabPressed = true,
              OnSpacePressed = true, OnEditFocusGained = true, OnEditFocusLost = true, OnCursorChanged = true,
              OnTextSet = true, OnInputLanguageChanged = true, OnArrowPressed = true, OnCharComposition = true },
  Slider = { OnValueChanged = true, OnMinMaxChanged = true },
  ScrollFrame = { OnScrollRangeChanged = true, OnVerticalScroll = true, OnHorizontalScroll = true },
}

local function isFrame(o) return o.kind == "frame" end

local function run(o, script, ...)
  local fn = o.scripts and o.scripts[script]
  if fn then fn(o, ...) end
end

----------------------------------------------------------------------------------------------------
-- Text measuring
----------------------------------------------------------------------------------------------------

-- A byte that starts a UTF-8 character (not one of its continuation bytes).
local function startsChar(byte) return byte < 128 or byte >= 192 end
local function continuesChar(byte) return byte >= 128 and byte < 192 end

-- The text as drawn: colour codes and the reset take no room, a texture escape is two characters wide.
local function plain(text)
  text = tostring(text or "")
  text = text:gsub("||", "\1")
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "\2\2"):gsub("|n", "\n")
  return (text:gsub("\1", "|"))
end

local function charCount(s)
  local n = 0
  for i = 1, #s do
    if startsChar(s:byte(i)) then n = n + 1 end
  end
  return n
end

-- word cut into pieces of at most maxChars characters.
local function pieces(word, maxChars)
  local out, from, count = {}, 1, 0
  for i = 1, #word do
    if startsChar(word:byte(i)) then
      if count == maxChars then
        out[#out + 1] = word:sub(from, i - 1)
        from, count = i, 0
      end
      count = count + 1
    end
  end
  out[#out + 1] = word:sub(from)
  return out
end

-- Lines of text wrapped at spaces to maxChars characters (nil: only at line breaks). With
-- splitWords a word longer than a line is cut at the line's end; without, it stays whole.
local function wrapLines(text, maxChars, splitWords)
  local lines = {}
  for para in (text .. "\n"):gmatch("(.-)\n") do
    if not maxChars or charCount(para) <= maxChars then
      lines[#lines + 1] = para
    else
      local current = ""
      for word in para:gmatch("%S+") do
        if splitWords and charCount(word) > maxChars then
          if current ~= "" then lines[#lines + 1] = current end
          local cut = pieces(word, maxChars)
          for i = 1, #cut - 1 do lines[#lines + 1] = cut[i] end
          current, word = "", cut[#cut]
        end
        local candidate = current == "" and word or (current .. " " .. word)
        if current ~= "" and charCount(candidate) > maxChars then
          lines[#lines + 1] = current
          current = word
        else
          current = candidate
        end
      end
      lines[#lines + 1] = current
    end
  end
  if #lines == 0 then lines[1] = "" end
  return lines
end

----------------------------------------------------------------------------------------------------
-- Geometry
----------------------------------------------------------------------------------------------------

local function effectiveScale(o)
  local s = 1
  while o do
    if o.scale then s = s * o.scale end
    o = o.parent
  end
  return s
end

local resolve

-- How many characters of this font size fit in widthUnits, at least one.
local function charsThatFit(widthUnits, fontSize)
  return math.max(1, math.floor(widthUnits / (fontSize * CHAR_WIDTH) + EPS))
end

-- The height of lineCount lines: spacing goes between lines, not after the last.
local function linesHeight(o, lineCount)
  return lineCount * (o.fontSize + (o.spacing or 0)) - (o.spacing or 0)
end

-- Width in the region's own units when both sides are not anchored: the width set, or a font
-- string's text width. nil when there is none.
local function ownWidth(o)
  if o.width and o.width > 0 then return o.width end
  if o.kind == "fontstring" then return o:GetUnboundedStringWidth() end
  return nil
end

local function fontLines(o, widthUnits)
  local text = plain(o.text)
  local maxChars
  if widthUnits and o.wordWrap and o.fontSize then
    maxChars = charsThatFit(widthUnits, o.fontSize)
  end
  local lines = wrapLines(text, maxChars, o.nonSpaceWrap)
  local limit = o.maxLines and o.maxLines > 0 and o.maxLines or nil
  if not o.wordWrap then limit = 1 end
  if limit and #lines > limit then
    local cut = {}
    for i = 1, limit do cut[i] = lines[i] end
    return cut, true
  end
  return lines, false
end

local function ownHeight(o, widthUnits, constrained)
  -- A multi-line edit box is as tall as its text, whatever height it was given.
  if o.objectType == "EditBox" and o.multiLine and o.fontSize then
    local maxChars = widthUnits and widthUnits > 0 and charsThatFit(widthUnits, o.fontSize) or nil
    return #wrapLines(o.text or "", maxChars, true) * (o.fontSize + (o.spacing or 0))
  end
  if o.height and o.height > 0 then return o.height end
  if o.kind == "fontstring" then
    if not o.fontSize then return 0 end
    local lines = fontLines(o, constrained and widthUnits or nil)
    return linesHeight(o, #lines)
  end
  return nil
end

-- While reflow works through the watchers nothing moves, so each region's rect is worked out once
-- for the pass (memo); a script that runs ends the pass's memo, since it may move things.
local memo

-- left, bottom, width, height in screen units, or nil.
resolve = function(o)
  if memo then
    local m = memo[o]
    if m then return m[1], m[2], m[3], m[4] end
  end
  if o.resolving then error("anchor cycle: a region is anchored, through others, to itself", 3) end
  o.resolving = true
  local ok, l, b, w, h = pcall(function()
    local scale = effectiveScale(o)
    local owner = o.scrollOwner
    if owner then   -- a scroll child hangs from its scroll frame's top left, moved by the scroll
      local ownerLeft, ownerBottom, _, ownerHeight = resolve(owner)
      if not ownerLeft or not (o.width and o.width > 0) then return nil end
      local own = ownHeight(o, o.width, true)
      if not (own and own > 0) then return nil end
      local childWidth, childHeight = o.width * scale, own * scale
      return ownerLeft - (owner.hscroll or 0) * scale, ownerBottom + ownerHeight + (owner.vscroll or 0) * scale - childHeight,
        childWidth, childHeight
    end
    if #o.points == 0 then return nil end
    local left, right, centerX, bottom, top, centerY
    for _, p in ipairs(o.points) do
      local relLeft, relBottom, relWidth, relHeight
      if p.rel then
        relLeft, relBottom, relWidth, relHeight = resolve(p.rel)
        if not relLeft then return nil end
      else
        relLeft, relBottom, relWidth, relHeight = 0, 0, SCREEN_W, SCREEN_H
      end
      local relFactor = POINTS[p.relPoint]
      local x, y = relLeft + relWidth * relFactor[1] + p.x * scale, relBottom + relHeight * relFactor[2] + p.y * scale
      local pointFactor = POINTS[p.point]
      if pointFactor[1] == 0 then left = x elseif pointFactor[1] == 1 then right = x else centerX = x end
      if pointFactor[2] == 0 then bottom = y elseif pointFactor[2] == 1 then top = y else centerY = y end
    end
    local width, constrained
    if left and right then
      width, constrained = right - left, true
    else
      local own = ownWidth(o)
      if not own then return nil end
      width, constrained = own * scale, (o.width or 0) > 0
      if left then -- as given
      elseif right then left = right - width
      elseif centerX then left = centerX - width / 2
      else return nil end
    end
    local height
    if bottom and top then
      height = top - bottom
    else
      local own = ownHeight(o, width / scale, constrained)
      if not own then return nil end
      height = own * scale
      if bottom then -- as given
      elseif top then bottom = top - height
      elseif centerY then bottom = centerY - height / 2
      else return nil end
    end
    return left, bottom, width, height
  end)
  o.resolving = nil
  if not ok then error(l, 0) end
  if memo then memo[o] = { l, b, w, h } end
  return l, b, w, h
end

-- The width a font string wraps in, in its own units: set, or given by two anchors. nil when free.
local function wrapWidth(o)
  if o.width and o.width > 0 then return o.width end
  local left, right
  for _, p in ipairs(o.points) do
    local x = POINTS[p.point][1]
    if x == 0 then left = true elseif x == 1 then right = true end
  end
  if left and right then
    local _, _, w = resolve(o)
    if w then return w / effectiveScale(o) end
  end
  return nil
end

-- A region's size in its own units, or nil while it has no rect.
local function sizeNow(o)
  local ok, l, _, w, h = pcall(resolve, o)
  if not ok or not l then return nil end
  local s = effectiveScale(o)
  return w / s, h / s
end

-- Some frame's size, anchors, scale or parent changed: run OnSizeChanged on every frame whose
-- resolved size is no longer the one it was last told.
local function reflow()
  if #watchers == 0 then return end
  local list = {}
  for i = 1, #watchers do list[i] = watchers[i] end
  local outer = memo
  memo = {}
  for _, o in ipairs(list) do
    if o.scripts.OnSizeChanged then
      local w, h = sizeNow(o)
      if w and not (o.toldW and math.abs(w - o.toldW) <= EPS and math.abs(h - o.toldH) <= EPS) then
        o.toldW, o.toldH = w, h
        memo = nil
        run(o, "OnSizeChanged", w, h)
        memo = {}
      end
    end
  end
  memo = outer and {} or nil
end

----------------------------------------------------------------------------------------------------
-- Visibility
----------------------------------------------------------------------------------------------------

local function isVisible(o)
  while o do
    if not o.shown then return false end
    o = o.parent
  end
  return true
end

local function clearFocus(edit)
  if focus == edit then
    focus = nil
    run(edit, "OnEditFocusLost")
  end
end

-- o has just become visible (or hidden) on screen: tell it and everything shown under it.
local function notify(o, nowVisible)
  if not isFrame(o) then return end
  if nowVisible then run(o, "OnShow") end
  for _, kid in ipairs(o.kids) do
    if kid.shown then notify(kid, nowVisible) end
  end
  if not nowVisible then
    if focus == o then clearFocus(o) end
    run(o, "OnHide")
  end
end

local function setShown(o, flag)
  flag = flag and true or false
  if o.shown == flag then return end
  local parentVisible = not o.parent or isVisible(o.parent)
  o.shown = flag
  if parentVisible then notify(o, flag) end
end

----------------------------------------------------------------------------------------------------
-- Region: what frames, textures and font strings share
----------------------------------------------------------------------------------------------------

local Region = {}

function Region:GetObjectType() return self.objectType end
function Region:IsObjectType(objectType)
  if objectType == self.objectType then return true end
  if objectType == "Region" then return true end
  return objectType == "Frame" and isFrame(self)
end
function Region:GetName() return self.name end
function Region:GetParent() return self.parent end

function Region:SetParent(parent)
  if type(parent) == "string" then parent = _G[parent] end
  if parent == self.parent then return end
  local was = isVisible(self)
  if self.parent then
    for i, kid in ipairs(self.parent.kids) do
      if kid == self then table.remove(self.parent.kids, i) break end
    end
  end
  self.parent = parent
  if parent then parent.kids[#parent.kids + 1] = self end
  local now = isVisible(self)
  if was ~= now then notify(self, now) end
  if isFrame(self) then reflow() end
end

-- SetPoint(point [, relativeTo [, relativePoint]] [, x, y]): the arguments after point shift with
-- what is given, so they are read by type.
function Region:SetPoint(point, a, b, c, d)
  if not POINTS[point] then error("SetPoint: unknown point " .. tostring(point), 2) end
  local rel, relPoint, x, y
  if type(a) == "number" then
    rel, x, y = self.parent, a, b
  elseif a == nil and type(b) == "string" then
    rel, relPoint, x, y = nil, b, c, d          -- an explicit nil: the screen
  else
    rel = a
    if rel == nil then rel = self.parent end
    if type(b) == "number" then x, y = b, c else relPoint, x, y = b, c, d end
  end
  if type(rel) == "string" then
    local named = _G[rel]
    if type(named) ~= "table" then error("SetPoint: no frame named " .. rel, 2) end
    rel = named
  end
  if rel == self then error("SetPoint: a region cannot be anchored to itself", 2) end
  relPoint = relPoint or point
  if not POINTS[relPoint] then error("SetPoint: unknown relative point " .. tostring(relPoint), 2) end
  if (x ~= nil and type(x) ~= "number") or (y ~= nil and type(y) ~= "number") then error("SetPoint: offsets must be numbers", 2) end
  local entry = { point = point, rel = rel, relPoint = relPoint, x = x or 0, y = y or 0 }
  for i, p in ipairs(self.points) do
    if p.point == point then
      self.points[i] = entry
      if isFrame(self) then reflow() end
      return
    end
  end
  self.points[#self.points + 1] = entry
  if isFrame(self) then reflow() end
end

function Region:ClearAllPoints() self.points = {} end
function Region:SetAllPoints(rel)
  if type(rel) == "string" then rel = _G[rel] end
  if rel == nil or rel == true then rel = self.parent end
  self.points = {
    { point = "TOPLEFT", rel = rel, relPoint = "TOPLEFT", x = 0, y = 0 },
    { point = "BOTTOMRIGHT", rel = rel, relPoint = "BOTTOMRIGHT", x = 0, y = 0 },
  }
  if isFrame(self) then reflow() end
end
function Region:GetNumPoints() return #self.points end
function Region:GetPoint(i)
  local p = self.points[i or 1]
  if p then return p.point, p.rel, p.relPoint, p.x, p.y end
end

local function number(v, what)
  if type(v) ~= "number" then error(what .. ": expected a number, got " .. type(v), 3) end
  return v
end
local function applySize(self, w, h)
  local changed = w ~= self.width or h ~= self.height
  self.width, self.height = w, h
  if not changed or not isFrame(self) then return end
  -- With no rect yet the size set is the size there is.
  if self.scripts.OnSizeChanged and not sizeNow(self) then
    self.toldW, self.toldH = w or 0, h or 0
    run(self, "OnSizeChanged", w or 0, h or 0)
  end
  reflow()
end
function Region:SetSize(w, h) applySize(self, number(w, "SetSize"), number(h, "SetSize")) end
function Region:SetWidth(w) applySize(self, number(w, "SetWidth"), self.height) end
function Region:SetHeight(h) applySize(self, self.width, number(h, "SetHeight")) end

function Region:GetWidth()
  local _, _, w = resolve(self)
  if w then return w / effectiveScale(self) end
  return self.width or 0
end
function Region:GetHeight()
  local _, _, _, h = resolve(self)
  if h then return h / effectiveScale(self) end
  return self.height or 0
end
function Region:GetSize() return self:GetWidth(), self:GetHeight() end
function Region:GetRect()
  local l, b, w, h = resolve(self)
  if not l then return nil end
  local s = effectiveScale(self)
  return l / s, b / s, w / s, h / s
end
function Region:GetLeft() local l = self:GetRect() return l end
function Region:GetBottom() local _, b = self:GetRect() return b end
function Region:GetRight() local l, _, w = self:GetRect() return l and l + w end
function Region:GetTop() local _, b, _, h = self:GetRect() return b and b + h end
function Region:GetCenter()
  local l, b, w, h = self:GetRect()
  if l then return l + w / 2, b + h / 2 end
end

function Region:Show() setShown(self, true) end
function Region:Hide() setShown(self, false) end
function Region:SetShown(flag) setShown(self, flag) end
function Region:IsShown() return self.shown end
function Region:IsVisible() return isVisible(self) end
function Region:SetAlpha(a) self.alpha = number(a, "SetAlpha") end
function Region:GetAlpha() return self.alpha or 1 end
function Region:GetEffectiveScale() return effectiveScale(self) end
-- Whether the mouse (MOCK.cursorX, MOCK.cursorY, in screen units) lies over the region's rect,
-- moved by the optional offsets as the game's IsMouseOver(offsetTop, offsetBottom, offsetLeft,
-- offsetRight) does: each is added to that edge (10, -10, -10, 10 grows the rect by 10 all round).
-- The mouse is nowhere until a test puts it somewhere (mouseTo, drag). A hidden region is not under it.
function Region:IsMouseOver(top, bottom, left, right)
  local x, y = MOCK.cursorX, MOCK.cursorY
  if x == nil or y == nil or not isVisible(self) then return false end
  local l, b, w, h = resolve(self)
  if not l then return false end
  return x >= l + (left or 0) - EPS and x <= l + w + (right or 0) + EPS
     and y >= b + (bottom or 0) - EPS and y <= b + h + (top or 0) + EPS
end

local function copyInto(o, methods)
  for k, v in pairs(methods) do o[k] = v end
end

-- A setter that only remembers what it was given, and its getter.
local function remember(methods, name, default)
  local key = name:sub(1, 1):lower() .. name:sub(2)
  methods["Set" .. name] = function(self, ...) self[key] = { ... } end
  methods["Get" .. name] = function(self)
    local v = self[key]
    if v then return unpack(v) end
    return default
  end
end

----------------------------------------------------------------------------------------------------
-- Texture
----------------------------------------------------------------------------------------------------

local Texture = {}
-- wrapH, wrapV: "CLAMP" (the default), "REPEAT" (tile) and so on; kept in .wrapH and .wrapV.
function Texture:SetTexture(path, wrapH, wrapV)
  if path ~= nil and type(path) ~= "string" and type(path) ~= "number" then error("SetTexture: expected a path", 2) end
  if (wrapH ~= nil and type(wrapH) ~= "string") or (wrapV ~= nil and type(wrapV) ~= "string") then
    error("SetTexture: a wrap mode is a string", 2)
  end
  self.texture, self.color, self.wrapH, self.wrapV = path, nil, wrapH, wrapV
end
function Texture:GetTexture() return self.texture end
function Texture:SetVertexColor(r, g, b, a)
  self.vertex = { number(r, "SetVertexColor"), number(g, "SetVertexColor"), number(b, "SetVertexColor"), a == nil and 1 or number(a, "SetVertexColor") }
end
function Texture:GetVertexColor()
  local v = self.vertex
  if v then return v[1], v[2], v[3], v[4] end
  return 1, 1, 1, 1
end
function Texture:SetDrawLayer(layer, sub) self.layer, self.sublevel = layer, sub or 0 end
function Texture:GetDrawLayer() return self.layer, self.sublevel end
remember(Texture, "TexCoord")
remember(Texture, "BlendMode", "BLEND")
function Texture:SetHorizTile(on) self.horizTile = on and true or false end
function Texture:SetVertTile(on) self.vertTile = on and true or false end
function Texture:SetDesaturated(on) self.desaturated = on and true or false end
function Texture:SetRotation(r) self.rotation = r end
function Texture:SetSnapToPixelGrid(on) self.snap = on end
function Texture:SetTexelSnappingBias(bias) self.snapBias = bias end

local function setColorTexture(self, r, g, b, a)
  self.color = { number(r, "SetColorTexture"), number(g, "SetColorTexture"), number(b, "SetColorTexture"), a == nil and 1 or number(a, "SetColorTexture") }
  self.texture = nil
end

----------------------------------------------------------------------------------------------------
-- Fonts and FontString
----------------------------------------------------------------------------------------------------

local FontInstance = {}
function FontInstance:SetFont(file, size, flags)
  if type(file) ~= "string" or type(size) ~= "number" or size <= 0 then return false end
  if MOCK.badFonts and MOCK.badFonts[file] then return false end
  self.fontFile, self.fontSize, self.fontFlags = file, size, flags or ""
  return true
end
function FontInstance:GetFont()
  if self.fontFile then return self.fontFile, self.fontSize, self.fontFlags end
end
function FontInstance:SetFontObject(font)
  if type(font) == "string" then font = _G[font] end
  if type(font) ~= "table" or not font.GetFont then error("SetFontObject: expected a font object", 2) end
  self.fontFile, self.fontSize, self.fontFlags = font:GetFont()
  self.fontObject = font
end
function FontInstance:GetFontObject() return self.fontObject end
function FontInstance:SetTextColor(r, g, b, a)
  self.textColor = { number(r, "SetTextColor"), number(g, "SetTextColor"), number(b, "SetTextColor"), a == nil and 1 or number(a, "SetTextColor") }
end
function FontInstance:GetTextColor()
  local c = self.textColor
  if c then return c[1], c[2], c[3], c[4] end
  return 1, 1, 1, 1
end
function FontInstance:SetJustifyH(j) self.justifyH = j end
function FontInstance:GetJustifyH() return self.justifyH or "CENTER" end
function FontInstance:SetJustifyV(j) self.justifyV = j end
function FontInstance:GetJustifyV() return self.justifyV or "MIDDLE" end
function FontInstance:SetSpacing(n) self.spacing = number(n, "SetSpacing") end
function FontInstance:GetSpacing() return self.spacing or 0 end
remember(FontInstance, "ShadowColor")
remember(FontInstance, "ShadowOffset")

local FontString = {}
function FontString:SetText(text)
  if not self.fontFile then error("FontString:SetText(): Font not set", 2) end
  self.text = text == nil and "" or tostring(text)
end
function FontString:SetFormattedText(fmt, ...) self:SetText(string.format(fmt, ...)) end
function FontString:GetText() return self.text ~= "" and self.text or nil end
function FontString:SetWordWrap(on) self.wordWrap = on and true or false end
function FontString:CanWordWrap() return self.wordWrap end
function FontString:SetNonSpaceWrap(on) self.nonSpaceWrap = on and true or false end
function FontString:SetMaxLines(n) self.maxLines = n end
function FontString:GetMaxLines() return self.maxLines or 0 end
function FontString:SetDrawLayer(layer, sub) self.layer, self.sublevel = layer, sub or 0 end
function FontString:GetDrawLayer() return self.layer, self.sublevel end
function FontString:GetLineHeight() return (self.fontSize or 0) + (self.spacing or 0) end
function FontString:GetUnboundedStringWidth()
  if not self.fontSize then return 0 end
  local widest = 0
  for _, line in ipairs(wrapLines(plain(self.text))) do widest = math.max(widest, charCount(line)) end
  return widest * self.fontSize * CHAR_WIDTH
end
function FontString:GetNumLines()
  if not self.fontSize or plain(self.text) == "" then return 0 end
  return #fontLines(self, wrapWidth(self))
end
function FontString:GetStringWidth()
  if not self.fontSize then return 0 end
  local widest = 0
  for _, line in ipairs((fontLines(self, wrapWidth(self)))) do widest = math.max(widest, charCount(line)) end
  local width = widest * self.fontSize * CHAR_WIDTH
  local limit = wrapWidth(self)
  if limit and width > limit then return limit end
  return width
end
function FontString:GetStringHeight()
  if not self.fontSize then return 0 end
  return linesHeight(self, math.max(1, #fontLines(self, wrapWidth(self))))
end
function FontString:GetWrappedWidth() return self:GetStringWidth() end
function FontString:IsTruncated()
  if not self.fontSize then return false end
  local limit = wrapWidth(self)
  local lines, cut = fontLines(self, limit)
  if cut then return true end
  if limit then
    for _, line in ipairs(lines) do
      if charCount(line) * self.fontSize * CHAR_WIDTH > limit + EPS then return true end
    end
  end
  return false
end

local function newRegion(parent, kind, objectType, name)
  local o = { kind = kind, objectType = objectType, name = name, parent = parent, points = {}, shown = true }
  copyInto(o, Region)
  if parent then parent.kids[#parent.kids + 1] = o end
  return o
end

local function applyFontTemplate(o, template)
  if template == nil then return end
  local font = type(template) == "string" and _G[template] or template
  if type(font) == "table" and font.GetFont then o:SetFontObject(font) end
end

local function newFontString(parent, name, layer, template)
  local o = newRegion(parent, "fontstring", "FontString", name)
  copyInto(o, FontInstance); copyInto(o, FontString)
  o.layer, o.sublevel, o.text, o.wordWrap = layer or "ARTWORK", 0, "", true
  applyFontTemplate(o, template)
  return o
end

local function newTexture(parent, name, layer, _, sublevel)
  local o = newRegion(parent, "texture", "Texture", name)
  copyInto(o, Texture)
  if not MOCK.noColorTexture then o.SetColorTexture = setColorTexture end
  o.layer, o.sublevel = layer or "ARTWORK", sublevel or 0
  return o
end

----------------------------------------------------------------------------------------------------
-- Frame
----------------------------------------------------------------------------------------------------

local Frame = {}

function Frame:SetScript(script, fn)
  local known = TYPE_SCRIPTS[self.objectType]
  if known and not FRAME_SCRIPTS[script] and not known[script] then
    error(self.objectType .. ':SetScript(): doesn\'t have a "' .. tostring(script) .. '" script', 2)
  end
  if fn ~= nil and type(fn) ~= "function" then error("SetScript: expected a function or nil", 2) end
  self.scripts[script] = fn
  if script == "OnSizeChanged" and fn and not self.watched then
    -- From here on it hears of a change; the size it has now is not news.
    self.watched = true
    watchers[#watchers + 1] = self
    self.toldW, self.toldH = sizeNow(self)
    if not self.toldW and (self.width or self.height) then self.toldW, self.toldH = self.width or 0, self.height or 0 end
  end
end
function Frame:HookScript(script, fn)
  local old = self.scripts[script]
  self:SetScript(script, old and function(...) old(...); fn(...) end or fn)
end
function Frame:HasScript(script)
  local known = TYPE_SCRIPTS[self.objectType]
  return not known or FRAME_SCRIPTS[script] == true or known[script] == true
end
function Frame:CreateTexture(name, layer, template, sublevel) return newTexture(self, name, layer, template, sublevel) end
function Frame:CreateFontString(name, layer, template) return newFontString(self, name, layer, template) end
function Frame:GetChildren()
  local out = {}
  for _, kid in ipairs(self.kids) do if isFrame(kid) then out[#out + 1] = kid end end
  return unpack(out)
end
function Frame:GetNumChildren() return select("#", self:GetChildren()) end
function Frame:GetRegions()
  local out = {}
  for _, kid in ipairs(self.kids) do if not isFrame(kid) then out[#out + 1] = kid end end
  return unpack(out)
end
function Frame:GetNumRegions() return select("#", self:GetRegions()) end
function Frame:SetScale(s)
  if type(s) ~= "number" or s <= 0 then error("SetScale: scale must be greater than 0", 2) end
  self.scale = s
  reflow()
end
function Frame:GetScale() return self.scale or 1 end
function Frame:SetFrameStrata(s) self.strata = s end
function Frame:GetFrameStrata() return self.strata or (self.parent and self.parent.GetFrameStrata and self.parent:GetFrameStrata()) or "MEDIUM" end
function Frame:SetFrameLevel(n) self.level = number(n, "SetFrameLevel") end
function Frame:GetFrameLevel()
  if self.level then return self.level end
  return self.parent and self.parent.GetFrameLevel and self.parent:GetFrameLevel() + 1 or 0
end
function Frame:SetToplevel(on) self.toplevel = on and true or false end
function Frame:Raise() self.raised = (self.raised or 0) + 1 end
function Frame:Lower() self.raised = (self.raised or 0) - 1 end
function Frame:SetID(id) self.id = id end
function Frame:GetID() return self.id or 0 end
-- The mouse has two halves: clicks (.mouse) and motion (.mouseMotion, OnEnter and OnLeave).
-- EnableMouse sets both. A frame taking motion only lets a click through to what is under it.
function Frame:EnableMouse(on) self.mouse = on and true or false; self.mouseMotion = self.mouse end
function Frame:IsMouseEnabled() return self.mouse == true end
function Frame:EnableMouseMotion(on) self.mouseMotion = on and true or false end
function Frame:SetMouseMotionEnabled(on) self.mouseMotion = on and true or false end
function Frame:IsMouseMotionEnabled() return self.mouseMotion == true end
function Frame:SetMouseClickEnabled(on) self.mouse = on and true or false end
function Frame:IsMouseClickEnabled() return self.mouse == true end
function Frame:EnableMouseWheel(on) self.mouseWheel = on and true or false end
function Frame:IsMouseWheelEnabled() return self.mouseWheel == true end
function Frame:SetMovable(on) self.movable = on and true or false end
function Frame:IsMovable() return self.movable == true end
function Frame:SetResizable(on) self.resizable = on and true or false end
function Frame:IsResizable() return self.resizable == true end
function Frame:SetClampedToScreen(on) self.clamped = on and true or false end
function Frame:IsClampedToScreen() return self.clamped == true end
function Frame:SetUserPlaced(on) self.userPlaced = on and true or false end
function Frame:IsUserPlaced() return self.userPlaced == true end
function Frame:SetClipsChildren(on) self.clips = on and true or false end
function Frame:DoesClipChildren() return self.clips == true end
function Frame:RegisterForDrag(...) self.dragButtons = { ... } end
-- Moving and sizing follow the mouse while a frame of the game passes (F.update) and once more
-- when they stop, as the game does: the frame is then held by its top left to the screen.
local function cursor() return MOCK.cursorX or 0, MOCK.cursorY or 0 end
-- grab(self) notes where the mouse and the frame (its left, top, width, height) were at the start.
local function follow(self)
  local start = self.moving or self.sizing
  if not start then return end
  local cx, cy = cursor()
  local scale = effectiveScale(self)
  local dx, dy = cx - start.cx, cy - start.cy
  if self.moving then
    local l, t = start.l + dx, start.t + dy
    if self.clamped then
      if l + start.w > SCREEN_W then l = SCREEN_W - start.w end
      if l < 0 then l = 0 end
      if t > SCREEN_H then t = SCREEN_H end
      if t - start.h < 0 then t = start.h end
    end
    self.points = { { point = "TOPLEFT", rel = nil, relPoint = "BOTTOMLEFT", x = l / scale, y = t / scale } }
    reflow()
  else
    local w, h = start.w / scale + dx / scale, start.h / scale - dy / scale
    local minW, minH, maxW, maxH = unpack(self.resizeBounds or {}, 1, 4)
    if minW and w < minW then w = minW end
    if minH and h < minH then h = minH end
    if maxW and maxW > 0 and w > maxW then w = maxW end
    if maxH and maxH > 0 and h > maxH then h = maxH end
    self.points = { { point = "TOPLEFT", rel = nil, relPoint = "BOTTOMLEFT", x = start.l / scale, y = start.t / scale } }
    applySize(self, w, h)
    reflow()
  end
end
local function grab(self)
  local l, b, w, h = resolve(self)
  if not l then return nil end
  local cx, cy = cursor()
  return { cx = cx, cy = cy, l = l, t = b + h, w = w, h = h }
end
function Frame:StartMoving()
  if not self.movable then error("StartMoving: the frame is not movable", 2) end
  self.moving = grab(self)
end
function Frame:StartSizing(point)
  if not self.resizable then error("StartSizing: the frame is not resizable", 2) end
  if point and point ~= "BOTTOMRIGHT" then error("StartSizing: the model sizes from BOTTOMRIGHT only", 2) end
  self.sizing = grab(self)
end
function Frame:StopMovingOrSizing()
  follow(self)
  self.moving, self.sizing = nil, nil
end
function Frame:IsMoving() return self.moving ~= nil end
function Frame:SetResizeBounds(minW, minH, maxW, maxH) self.resizeBounds = { minW, minH, maxW, maxH } end
function Frame:GetResizeBounds() if self.resizeBounds then return unpack(self.resizeBounds, 1, 4) end return 0, 0, 0, 0 end
remember(Frame, "HitRectInsets")

local Button = {}
local function buttonFontString(self)
  if not self.fontString then
    local fs = newFontString(self, nil, "ARTWORK")
    fs:SetPoint("CENTER")
    self.fontString = fs
    if self.normalFont then fs:SetFontObject(self.normalFont) end
  end
  return self.fontString
end
-- With no font the label is kept but not drawn, as in the game.
function Button:SetText(text)
  self.buttonText = text == nil and "" or tostring(text)
  local fs = buttonFontString(self)
  if fs.fontFile then fs:SetText(self.buttonText) end
end
function Button:SetFormattedText(fmt, ...) self:SetText(string.format(fmt, ...)) end
function Button:GetText() return self.buttonText ~= "" and self.buttonText or nil end
function Button:GetFontString() return self.fontString end
function Button:SetFontString(fs)
  self.fontString = fs
  if fs and self.buttonText and fs.fontFile then fs:SetText(self.buttonText) end
end
function Button:SetNormalFontObject(font)
  if type(font) == "string" then font = _G[font] end
  self.normalFont = font
  if self.fontString and font then
    self.fontString:SetFontObject(font)
    if self.buttonText then self.fontString:SetText(self.buttonText) end
  end
end
function Button:GetNormalFontObject() return self.normalFont end
function Button:SetHighlightFontObject(font) self.highlightFont = font end
function Button:SetDisabledFontObject(font) self.disabledFont = font end
function Button:GetTextWidth() return self.fontString and self.fontString:GetStringWidth() or 0 end
function Button:GetTextHeight() return self.fontString and self.fontString:GetStringHeight() or 0 end
function Button:SetPushedTextOffset(x, y) self.pushedOffset = { x, y } end
function Button:RegisterForClicks(...) self.clicks = { ... } end
function Button:Enable() self:SetEnabled(true) end
function Button:Disable() self:SetEnabled(false) end
function Button:SetEnabled(on)
  on = on and true or false
  if self.enabled == on then return end
  self.enabled = on
  run(self, on and "OnEnable" or "OnDisable")
end
function Button:IsEnabled() return self.enabled end
-- A disabled button gets no OnEnter or OnLeave unless this is on.
function Button:SetMotionScriptsWhileDisabled(on) self.motionWhileDisabled = on and true or false end
function Button:GetMotionScriptsWhileDisabled() return self.motionWhileDisabled == true end
function Button:LockHighlight() self.highlightLocked = true end
function Button:UnlockHighlight() self.highlightLocked = nil end
function Button:SetButtonState(state, locked) self.buttonState, self.stateLocked = state, locked end
function Button:GetButtonState() return self.buttonState or (self.enabled and "NORMAL" or "DISABLED") end
for _, which in ipairs({ "Normal", "Pushed", "Highlight", "Disabled" }) do
  local key = which:lower() .. "Texture"
  Button["Set" .. which .. "Texture"] = function(self, tex)
    if type(tex) ~= "table" then
      local made = self[key] and self[key].kind == "texture" and self[key] or newTexture(self, nil, "ARTWORK")
      made:SetTexture(tex); made:SetAllPoints(self)
      tex = made
    end
    self[key] = tex
  end
  Button["Get" .. which .. "Texture"] = function(self) return self[key] end
end
function Button:Click(button, down)
  if not self.enabled then return end
  run(self, "PreClick", button or "LeftButton", down or false)
  run(self, "OnClick", button or "LeftButton", down or false)
  run(self, "PostClick", button or "LeftButton", down or false)
end

local EditBox = {}
local function cutBytes(text, maxBytes)
  if #text <= maxBytes then return text end
  local keep = maxBytes   -- back off until the cut falls between characters
  while keep > 0 do
    local nextByte = text:byte(keep + 1)
    if not nextByte or startsChar(nextByte) then break end
    keep = keep - 1
  end
  return text:sub(1, keep)
end
local function cutLetters(text, maxLetters)
  local seen, i = 0, 1
  while i <= #text do
    if startsChar(text:byte(i)) then
      seen = seen + 1
      if seen > maxLetters then return text:sub(1, i - 1) end
    end
    i = i + 1
  end
  return text
end
local function admitted(self, text)
  text = tostring(text or "")
  if self.numeric then text = text:gsub("%D", "") end
  if not self.multiLine then text = text:gsub("[\r\n]", "") end
  if self.maxBytes and self.maxBytes > 0 then text = cutBytes(text, self.maxBytes - 1) end
  if self.maxLetters and self.maxLetters > 0 then text = cutLetters(text, self.maxLetters) end
  return text
end
local function setEditText(self, text, userInput)
  text = admitted(self, text)
  local changed = text ~= self.text
  self.text, self.cursor = text, #text
  if not userInput then run(self, "OnTextSet") end
  if changed then run(self, "OnTextChanged", userInput) end
end
function EditBox:SetText(text) setEditText(self, text, false) end
function EditBox:GetText() return self.text end
function EditBox:GetNumber() return tonumber(self.text) or 0 end
function EditBox:SetNumber(n) setEditText(self, tostring(n), false) end
-- text as it may go in at the cursor: what the box takes, cut to the bytes left before it is full.
local function fitting(self, text)
  text = tostring(text or "")
  if self.numeric then text = text:gsub("%D", "") end
  if not self.multiLine then text = text:gsub("[\r\n]", "") end
  if self.maxBytes and self.maxBytes > 0 then
    text = cutBytes(text, math.max(0, self.maxBytes - 1 - #self.text))
  end
  return text
end
local function insertAt(self, text, userInput)
  local at = math.min(self.cursor or #self.text, #self.text)
  local before = self.text
  text = fitting(self, text)
  local joined = admitted(self, before:sub(1, at) .. text .. before:sub(at + 1))
  self.text = joined
  self.cursor = math.min(#joined, at + #text)
  if joined ~= before then run(self, "OnTextChanged", userInput) end
end
function EditBox:Insert(text) insertAt(self, text, false) end
function EditBox:SetCursorPosition(n) self.cursor = math.max(0, math.min(#self.text, n)) end
function EditBox:GetCursorPosition() return self.cursor or 0 end
function EditBox:HighlightText(from, to) self.highlight = { from or 0, to or #self.text } end
function EditBox:SetFocus()
  if focus == self then return end
  if not isVisible(self) then return end
  if focus then clearFocus(focus) end
  focus = self
  run(self, "OnEditFocusGained")
end
function EditBox:ClearFocus() clearFocus(self) end
function EditBox:HasFocus() return focus == self end
function EditBox:SetAutoFocus(on) self.autoFocus = on and true or false end
function EditBox:IsAutoFocus() return self.autoFocus end
function EditBox:SetMultiLine(on) self.multiLine = on and true or false end
function EditBox:IsMultiLine() return self.multiLine == true end
function EditBox:SetMaxBytes(n) self.maxBytes = number(n, "SetMaxBytes") end
function EditBox:GetMaxBytes() return self.maxBytes or 0 end
function EditBox:SetMaxLetters(n) self.maxLetters = number(n, "SetMaxLetters") end
function EditBox:GetMaxLetters() return self.maxLetters or 0 end
function EditBox:SetNumeric(on) self.numeric = on and true or false end
function EditBox:IsNumeric() return self.numeric == true end
function EditBox:SetCountInvisibleLetters(on) self.countInvisible = on and true or false end
function EditBox:SetAltArrowKeyMode(on) self.altArrows = on and true or false end
function EditBox:SetBlinkSpeed(n) self.blink = n end
function EditBox:Enable() self:SetEnabled(true) end
function EditBox:Disable() self:SetEnabled(false) end
function EditBox:SetEnabled(on)
  self.enabled = on and true or false
  if not self.enabled then clearFocus(self) end
end
function EditBox:IsEnabled() return self.enabled end
remember(EditBox, "TextInsets")

local Slider = {}
function Slider:SetMinMaxValues(lo, hi)
  number(lo, "SetMinMaxValues"); number(hi, "SetMinMaxValues")
  if hi < lo then error("SetMinMaxValues: the maximum is below the minimum", 2) end
  self.min, self.max = lo, hi
  run(self, "OnMinMaxChanged", lo, hi)
  if self.value then self:SetValue(self.value) end
end
function Slider:GetMinMaxValues() return self.min or 0, self.max or 0 end
function Slider:SetValue(v, treatAsMouseEvent)
  number(v, "SetValue")
  local lo, hi = self:GetMinMaxValues()
  if v < lo then v = lo elseif v > hi then v = hi end
  if v == self.value then return end
  self.value = v
  run(self, "OnValueChanged", v, treatAsMouseEvent and true or false)
end
function Slider:GetValue() return self.value or self.min or 0 end
function Slider:SetValueStep(step) self.step = number(step, "SetValueStep") end
function Slider:GetValueStep() return self.step or 0 end
function Slider:SetObeyStepOnDrag(on) self.obeyStep = on and true or false end
function Slider:SetOrientation(o) self.orientation = o end
function Slider:GetOrientation() return self.orientation or "VERTICAL" end
function Slider:SetThumbTexture(tex)
  if type(tex) ~= "table" then
    local made = newTexture(self, nil, "ARTWORK"); made:SetTexture(tex); tex = made
  end
  self.thumb = tex
end
function Slider:GetThumbTexture() return self.thumb end
function Slider:Enable() self.enabled = true end
function Slider:Disable() self.enabled = false end
function Slider:SetEnabled(on) self.enabled = on and true or false end
function Slider:IsEnabled() return self.enabled end

local ScrollFrame = {}
function ScrollFrame:SetScrollChild(child)
  if self.scrollChild then self.scrollChild.scrollOwner = nil end
  self.scrollChild = child
  if child then
    if child.parent ~= self then child:SetParent(self) end
    child.scrollOwner = self
  end
end
function ScrollFrame:GetScrollChild() return self.scrollChild end
function ScrollFrame:SetVerticalScroll(offset)
  number(offset, "SetVerticalScroll")
  if offset == self.vscroll then return end
  self.vscroll = offset
  run(self, "OnVerticalScroll", offset)
end
function ScrollFrame:GetVerticalScroll() return self.vscroll or 0 end
function ScrollFrame:SetHorizontalScroll(offset)
  number(offset, "SetHorizontalScroll")
  if offset == self.hscroll then return end
  self.hscroll = offset
  run(self, "OnHorizontalScroll", offset)
end
function ScrollFrame:GetHorizontalScroll() return self.hscroll or 0 end
function ScrollFrame:GetVerticalScrollRange()
  local child = self.scrollChild
  if not child then return 0 end
  return math.max(0, (ownHeight(child, child.width, true) or 0) - self:GetHeight())
end
function ScrollFrame:GetHorizontalScrollRange()
  local child = self.scrollChild
  if not child then return 0 end
  return math.max(0, (child.width or 0) - self:GetWidth())
end
function ScrollFrame:UpdateScrollChildRect() end

local TYPES = { Button = Button, EditBox = EditBox, Slider = Slider, ScrollFrame = ScrollFrame }

-- Turn the event-only frame the mock made into a modelled one.
function F.adopt(f, frameType, parent, template)
  -- The buff back card's secure button (UI/BuffBack.lua) is the one template the addon uses.
  if template ~= nil and template ~= "SecureActionButtonTemplate" and not (MOCK and MOCK.allowTemplates) then
    error("CreateFrame: template " .. tostring(template) .. ": this addon uses no templates (MOCK.allowTemplates lets a test)", 3)
  end
  if type(parent) == "string" then parent = _G[parent] end
  f.kind, f.objectType, f.parent = "frame", frameType or "Frame", parent
  f.points, f.kids, f.shown = {}, {}, true
  f.scripts = f.scripts or {}
  copyInto(f, Region); copyInto(f, Frame)
  local extra = TYPES[f.objectType]
  if extra then copyInto(f, extra) end
  if MOCK and MOCK.noMouseMotion then   -- an older client: the mouse is all or nothing
    f.EnableMouseMotion, f.SetMouseMotionEnabled, f.IsMouseMotionEnabled = nil, nil, nil
    f.SetMouseClickEnabled, f.IsMouseClickEnabled = nil, nil
  end
  if f.objectType == "Button" then f.enabled, f.mouse, f.mouseMotion = true, true, true end
  if f.objectType == "EditBox" then
    copyInto(f, FontInstance)
    f.enabled, f.mouse, f.mouseMotion, f.text, f.cursor, f.autoFocus = true, true, true, "", 0, true
  end
  if f.objectType == "Slider" then f.enabled, f.mouse, f.mouseMotion = true, true, true end
  if parent then parent.kids[#parent.kids + 1] = f end
  return f
end

-- The globals a UI needs. set(name, value) is the mock's own installer, so they go with the rest.
function F.install(set, mock)
  MOCK = mock
  focus = nil
  watchers = {}
  local ui = CreateFrame("Frame", "UIParent")
  ui:SetSize(SCREEN_W, SCREEN_H)
  ui.points = { { point = "BOTTOMLEFT", rel = nil, relPoint = "BOTTOMLEFT", x = 0, y = 0 } }
  -- As in the game, UIParent always covers the screen: scaled, it is that much larger in its own units.
  function ui:SetScale(s)
    Frame.SetScale(self, s)
    self:SetSize(SCREEN_W / s, SCREEN_H / s)
  end
  local clientFont = MOCK.clientFont or "Fonts\\FRIZQT__.TTF"
  set("CreateFont", function(name)
    local font = { kind = "font", objectType = "Font", name = name }
    copyInto(font, FontInstance)
    function font:GetObjectType() return "Font" end
    function font:GetName() return self.name end
    if name then set(name, font) end
    return font
  end)
  for name, size in pairs({ GameFontNormal = 12, GameFontHighlight = 12, GameFontDisable = 12, GameFontNormalSmall = 10,
                            GameFontHighlightSmall = 10, GameFontNormalLarge = 16, ChatFontNormal = 14 }) do
    CreateFont(name):SetFont(clientFont, size, "")
  end
  set("GetScreenWidth", function() return SCREEN_W end)
  set("GetScreenHeight", function() return SCREEN_H end)
  set("GetPhysicalScreenSize", function() return MOCK.physicalWidth or SCREEN_W, MOCK.physicalHeight or SCREEN_H end)
  set("GetCursorPosition", function() return MOCK.cursorX or 0, MOCK.cursorY or 0 end)
  set("IsMouseButtonDown", function() return MOCK.mouseDown == true end)
  set("UISpecialFrames", {})
  set("GetCurrentKeyBoardFocus", function() return focus end)
  -- The minimap: a 140 x 140 frame near the top right of the screen.
  local minimap = CreateFrame("Frame", "Minimap", ui)
  minimap:SetSize(140, 140)
  minimap:SetPoint("TOPRIGHT", ui, "TOPRIGHT", -20, -20)
  -- The font the client draws its own text in: FRIZQT on a Latin client, another file elsewhere.
  set("STANDARD_TEXT_FONT", MOCK.standardFont or "Fonts\\FRIZQT__.TTF")

  -- The game's tooltip: hidden until it has an owner and a line; SetOwner empties it, Hide lets
  -- the owner go. Its lines are in .lines ({ text, r, g, b, wrap }) and its anchor in .anchor.
  local tip = CreateFrame("GameTooltip", "GameTooltip", ui)
  tip.shown, tip.lines = false, {}
  local function addLine(self, text, r, g, b, wrap)
    if type(text) ~= "string" and type(text) ~= "number" then error("GameTooltip: expected text", 3) end
    self.lines[#self.lines + 1] = { text = tostring(text), r = r, g = g, b = b, wrap = wrap and true or false }
  end
  function tip:SetOwner(owner, anchor, x, y)
    if type(owner) ~= "table" or owner.kind ~= "frame" then error("GameTooltip:SetOwner(): expected a frame", 2) end
    setShown(self, false)
    self.lines, self.owner, self.anchor, self.anchorX, self.anchorY = {}, owner, anchor or "ANCHOR_LEFT", x or 0, y or 0
  end
  function tip:GetOwner() return self.owner end
  function tip:IsOwned(frame) return self.owner ~= nil and self.owner == frame end
  function tip:GetAnchorType() return self.anchor end
  function tip:ClearLines() self.lines = {} end
  function tip:NumLines() return #self.lines end
  function tip:AddLine(text, r, g, b, wrap) addLine(self, text, r, g, b, wrap) end
  function tip:SetText(text)
    self.lines = {}
    addLine(self, text)
    if self.owner then setShown(self, true) end
  end
  function tip:Show()
    if self.owner and #self.lines > 0 then setShown(self, true) end
  end
  function tip:Hide()
    setShown(self, false)
    self.owner, self.lines = nil, {}
  end
  function tip:SetShown(flag) if flag then self:Show() else self:Hide() end end
end

----------------------------------------------------------------------------------------------------
-- Helpers for the tests
----------------------------------------------------------------------------------------------------

-- One frame of the game, seconds long, as far as frames go: OnUpdate(elapsed) on every visible
-- frame that has one. MOCK.advance moves the clock and the timers first and then calls this.
function F.update(elapsed)
  for _, f in ipairs(MOCK.frames) do
    if f.kind == "frame" and (f.moving or f.sizing) then follow(f) end
  end
  local list = {}
  for _, f in ipairs(MOCK.frames) do
    if f.kind == "frame" and f.scripts.OnUpdate then list[#list + 1] = f end
  end
  for _, f in ipairs(list) do
    if f.scripts.OnUpdate and isVisible(f) then run(f, "OnUpdate", elapsed) end
  end
end

local H = F.helpers

-- A key pressed (down true) or let go (down false) that an override binding sends to a button
-- (SetOverrideBindingClick): as in the game, the click reaches the button only for the half it is
-- registered for ("AnyDown", "LeftButtonUp", ...). Returns whether an override took the key.
function H.pressKey(key, down)
  local override = MOCK.overrides and MOCK.overrides[key]
  if not override then return false end
  local button = _G[override.button]
  if type(button) ~= "table" or button.objectType ~= "Button" then return true end
  local mouse = override.mouse or "LeftButton"
  local half = down and "Down" or "Up"
  for _, name in ipairs(button.clicks or { "LeftButtonUp" }) do
    if name == "Any" .. half or name == mouse .. half then button:Click(mouse, down and true or false) break end
  end
  return true
end

-- Whether above cuts off what is drawn of below, one of its children: it clips its children, or it
-- is the ScrollFrame below scrolls in.
local function clipsChild(above, below)
  return above.clips or (above.objectType == "ScrollFrame" and above.scrollChild == below)
end

-- o lies wholly outside a ScrollFrame it scrolls in, or a frame above it that clips its children.
local function clipped(o)
  local l, b, w, h = resolve(o)
  if not l then return false end
  local below, above = o, o.parent
  while above do
    if clipsChild(above, below) then
      local al, ab, aw, ah = resolve(above)
      if al and (l + w <= al + EPS or l >= al + aw - EPS or b + h <= ab + EPS or b >= ab + ah - EPS) then return true end
    end
    below, above = above, above.parent
  end
  return false
end

-- What a player could see: shown, every parent shown, and not clipped away.
local function onScreen(o) return isVisible(o) and not clipped(o) end

function H.rect(o) return resolve(o) end
function H.visible(o) return onScreen(o) end

local function need(o, what)
  local l, b, w, h = resolve(o)
  if not l then error(what .. ": a frame has no rect (no anchors, or an axis with no size)", 3) end
  return l, b, w, h
end

-- The inner rect (cl, cb, cw, ch) lies inside the outer one (pl, pb, pw, ph); edges may touch.
local function rectInside(cl, cb, cw, ch, pl, pb, pw, ph)
  return cl >= pl - EPS and cb >= pb - EPS and cl + cw <= pl + pw + EPS and cb + ch <= pb + ph + EPS
end

-- child lies inside parent (edges may touch).
function H.within(child, parent)
  local cl, cb, cw, ch = need(child, "within")
  local pl, pb, pw, ph = need(parent, "within")
  return rectInside(cl, cb, cw, ch, pl, pb, pw, ph)
end

-- The part of o the game draws: its rect cut to every ScrollFrame it scrolls in and every frame
-- above it that clips its children. l, b, w, h, or nil when none of it is drawn.
function H.drawnRect(o)
  local l, b, w, h = need(o, "drawnRect")
  local r, t = l + w, b + h
  local below, above = o, o.parent
  while above do
    if clipsChild(above, below) then
      local al, ab, aw, ah = resolve(above)
      if al then
        l, b = math.max(l, al), math.max(b, ab)
        r, t = math.min(r, al + aw), math.min(t, ab + ah)
      end
    end
    below, above = above, above.parent
  end
  if r - l <= EPS or t - b <= EPS then return nil end
  return l, b, r - l, t - b
end

-- What the game draws of child lies inside parent (edges may touch): a part scrolled out of view
-- does not count.
function H.drawnWithin(child, parent)
  local cl, cb, cw, ch = H.drawnRect(child)
  if not cl then return true end
  local pl, pb, pw, ph = need(parent, "drawnWithin")
  return rectInside(cl, cb, cw, ch, pl, pb, pw, ph)
end

-- a and b share some area (touching edges do not count).
function H.overlap(a, b)
  local al, ab, aw, ah = need(a, "overlap")
  local bl, bb, bw, bh = need(b, "overlap")
  return al < bl + bw - EPS and bl < al + aw - EPS and ab < bb + bh - EPS and bb < ab + ah - EPS
end

-- Every frame, texture and font string under o (not o itself), in the order they were made,
-- children after their parent; with a predicate, only those it accepts.
function H.descendants(o, predicate)
  local out = {}
  local function walk(node)
    for _, kid in ipairs(node.kids or {}) do
      if not predicate or predicate(kid) then out[#out + 1] = kid end
      walk(kid)
    end
  end
  walk(o)
  return out
end

local function shownText(o)
  if o.kind == "fontstring" then return plain(o.text) end
  if o.objectType == "EditBox" then return o.text end
  return nil
end

-- All the text a player could read under o (o included), joined with spaces, in creation order.
function H.textOf(o)
  local parts = {}
  local function take(node)
    local text = shownText(node)
    if text and text ~= "" and onScreen(node) then parts[#parts + 1] = text end
  end
  take(o)
  for _, node in ipairs(H.descendants(o)) do take(node) end
  return table.concat(parts, " ")
end

-- The first visible font string or edit box under root whose text contains text (plain match).
function H.findText(root, text)
  local function match(node)
    local shown = shownText(node)
    return shown ~= nil and onScreen(node) and shown:find(text, 1, true) ~= nil
  end
  if match(root) then return root end
  for _, node in ipairs(H.descendants(root)) do
    if match(node) then return node end
  end
  return nil
end

-- Whether a player's click with this mouse button reaches the button's OnClick.
local function registeredFor(target, button)
  local list = target.clicks or { "LeftButtonUp" }
  for _, name in ipairs(list) do
    if name == "AnyUp" or name == "AnyDown" or name == button .. "Up" or name == button .. "Down" then return true end
  end
  return false
end

-- A left click as a player makes it: on a label or texture it lands on the nearest frame above it
-- that listens for clicks. Clicking what a player could not (hidden, clipped away, disabled, not
-- taking the mouse, behind a mouse-enabled frame that does not listen, nothing listening) is an error.
function H.click(o, button)
  button = button or "LeftButton"
  local target = o
  while target do
    if isFrame(target) and (target.scripts.OnClick or target.scripts.OnMouseDown or target.scripts.OnMouseUp
        or target.scripts.PreClick or target.scripts.PostClick) then break end
    target = target.parent
  end
  if not target then error("click: nothing there takes a click", 2) end
  if not isVisible(target) or not isVisible(o) then error("click: the frame is not visible", 2) end
  if clipped(target) or clipped(o) then error("click: the frame is clipped out of view", 2) end
  local between = o
  while between ~= target do
    if isFrame(between) and between.mouse == true then
      error("click: a mouse-enabled frame with no click script is in the way and swallows the click", 2)
    end
    between = between.parent
  end
  if target.mouse ~= true then error("click: the frame does not take the mouse (EnableMouse(true))", 2) end
  if target.enabled == false then error("click: the frame is disabled", 2) end
  run(target, "OnMouseDown", button)
  run(target, "OnMouseUp", button)
  if target.objectType == "Button" and registeredFor(target, button) then target:Click(button, false) end
  return target
end

-- Replace an edit box's contents by typing, as a player would after selecting it all.
function H.typeInto(edit, text)
  if edit.objectType ~= "EditBox" then error("typeInto: not an EditBox", 2) end
  if not isVisible(edit) then error("typeInto: the edit box is not visible", 2) end
  if clipped(edit) then error("typeInto: the edit box is clipped out of view", 2) end
  if edit.mouse ~= true then error("typeInto: the edit box does not take the mouse (EnableMouse(true))", 2) end
  if edit.enabled == false then error("typeInto: the edit box is disabled", 2) end
  edit:SetFocus()
  setEditText(edit, text, true)
end

-- The keys an edit box with the focus answers with a script of its own.
local EDIT_BOX_KEY_SCRIPTS = { ENTER = "OnEnterPressed", ESCAPE = "OnEscapePressed", TAB = "OnTabPressed" }

-- A key press: ENTER, ESCAPE and TAB go to the focused edit box's own scripts, anything else to
-- OnKeyDown of the frame given (or of the focused edit box).
function H.press(key, o)
  local edit = focus
  if edit and (o == nil or o == edit) and EDIT_BOX_KEY_SCRIPTS[key] then
    return run(edit, EDIT_BOX_KEY_SCRIPTS[key])
  end
  local target = o or edit
  if not target then error("press: no frame given and no edit box has the focus", 2) end
  if not isVisible(target) then error("press: the frame is not visible", 2) end
  run(target, "OnKeyDown", key)
end

function H.focused() return focus end

-- Put the mouse over the middle of o (or at x, y in screen units when given numbers). Only moves
-- the cursor: the test runs the OnEnter and OnLeave the game would send.
function H.mouseTo(o, y)
  if type(o) == "number" then MOCK.cursorX, MOCK.cursorY = o, y return end
  local l, b, w, h = need(o, "mouseTo")
  MOCK.cursorX, MOCK.cursorY = l + w / 2, b + h / 2
end

-- Type text at the cursor of the focused (or given) edit box one character at a time, as a player
-- does; a character the box has no room for is refused, and so are the ones after it.
function H.typeKeys(edit, text)
  if edit.objectType ~= "EditBox" then error("typeKeys: not an EditBox", 2) end
  if not onScreen(edit) then error("typeKeys: the edit box is not visible", 2) end
  if edit.enabled == false then error("typeKeys: the edit box is disabled", 2) end
  edit:SetFocus()
  local i = 1
  while i <= #text do
    local j = i + 1
    while j <= #text and continuesChar(text:byte(j)) do j = j + 1 end
    local char = text:sub(i, j - 1)
    if #fitting(edit, char) < #char then break end
    insertAt(edit, char, true)
    i = j
  end
end

-- Paste text at the cursor of the edit box (focusing it) as the client delivers a long paste: in
-- pieces (100 by default) cut between characters, each going in as the player's own doing with its
-- own OnTextChanged. Text the box has no room for is cut, as Insert cuts it.
function H.paste(edit, text, pieces)
  if edit.objectType ~= "EditBox" then error("paste: not an EditBox", 2) end
  if not onScreen(edit) then error("paste: the edit box is not visible", 2) end
  if edit.enabled == false then error("paste: the edit box is disabled", 2) end
  edit:SetFocus()
  local size = math.max(1, math.ceil(#text / (pieces or 100)))
  local i = 1
  while i <= #text do
    local j = math.min(#text, i + size - 1)
    while j < #text and continuesChar(text:byte(j + 1)) do j = j + 1 end
    insertAt(edit, text:sub(i, j), true)
    i = j + 1
  end
end

local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

-- A key press as the game hands it out. The edit box with the focus takes it (ENTER, ESCAPE and
-- TAB run its scripts). Otherwise every visible keyboard-enabled frame gets OnKeyDown, top strata
-- and level first, until one keeps the key (it has not set SetPropagateKeyboardInput(true)).
-- Returns the frame that kept the key, or nil when it went on to the game's own bindings.
function H.key(key)
  if focus then
    if EDIT_BOX_KEY_SCRIPTS[key] then run(focus, EDIT_BOX_KEY_SCRIPTS[key]) end
    return focus
  end
  local list = {}
  for i, f in ipairs(MOCK.frames) do
    if f.kind == "frame" and f.keyboard and isVisible(f) then
      list[#list + 1] = { frame = f, strata = STRATA[f:GetFrameStrata()] or STRATA.MEDIUM, level = f:GetFrameLevel(), order = i }
    end
  end
  table.sort(list, function(a, b)
    if a.strata ~= b.strata then return a.strata > b.strata end
    if a.level ~= b.level then return a.level > b.level end
    return a.order > b.order
  end)
  for _, entry in ipairs(list) do
    local f = entry.frame
    if f.keyboard and isVisible(f) then
      run(f, "OnKeyDown", key)
      if f.propagate ~= true then return f end
    end
  end
  -- The game's own Escape: CloseSpecialWindows hides every shown frame named in UISpecialFrames.
  -- When it closes nothing, the game opens its own menu (MOCK.gameMenu counts those).
  if key == "ESCAPE" then
    local closed = false
    for _, name in ipairs(type(UISpecialFrames) == "table" and UISpecialFrames or {}) do
      local f = _G[name]
      if type(f) == "table" and f.IsShown and f:IsShown() then f:Hide(); closed = true end
    end
    if not closed then MOCK.gameMenu = (MOCK.gameMenu or 0) + 1 end
  end
  return nil
end

-- Whether a frame said RegisterForDrag for this mouse button.
local function dragsWith(f, button)
  for _, name in ipairs(f.dragButtons or {}) do
    if name == button or name == button .. "Down" or name == button .. "Up" then return true end
  end
  return false
end

-- Press the left button on o (the mouse over its middle), move the mouse to x, y in screen units
-- while a frame of the game passes, and let go. The press lands on the nearest frame above o that
-- takes the mouse and listens for it. As in the game: a frame registered for drag with the left
-- button gets OnMouseDown, OnDragStart, the frame passing, OnDragStop and OnMouseUp, and never an
-- OnClick; any other gets OnMouseDown, the frame passing and OnMouseUp, and then, when it is a
-- Button let go of over itself, its OnClick.
function H.drag(o, x, y)
  local target = o
  while target do
    if isFrame(target) and target.mouse == true and (target.scripts.OnMouseDown or target.scripts.OnMouseUp
        or (dragsWith(target, "LeftButton") and (target.scripts.OnDragStart or target.scripts.OnDragStop))
        or target.scripts.OnClick) then break end
    target = target.parent
  end
  if not target then error("drag: nothing there takes a mouse press", 2) end
  if not onScreen(target) or not onScreen(o) then error("drag: the frame is not visible", 2) end
  if target.enabled == false then error("drag: the frame is disabled", 2) end
  local l, b, w, h = need(o, "drag")
  MOCK.cursorX, MOCK.cursorY = l + w / 2, b + h / 2
  MOCK.mouseDown = true
  run(target, "OnMouseDown", "LeftButton")
  local dragging = dragsWith(target, "LeftButton")
  MOCK.cursorX, MOCK.cursorY = x, y
  if dragging then run(target, "OnDragStart", "LeftButton") end
  F.update(0.01)
  MOCK.mouseDown = false
  if dragging then run(target, "OnDragStop") end
  run(target, "OnMouseUp", "LeftButton")
  if not dragging and target.objectType == "Button" and target.enabled ~= false and registeredFor(target, "LeftButton") then
    local tl, tb, tw, th = resolve(target)
    if tl and x >= tl and x <= tl + tw and y >= tb and y <= tb + th then target:Click("LeftButton", false) end
  end
  return target
end

-- Turn the mouse wheel over o: delta 1 is away from the player (up), -1 toward. It reaches the
-- nearest frame above o that has the wheel enabled and listens.
function H.wheel(o, delta)
  local target = o
  while target do
    if isFrame(target) and target.mouseWheel and target.scripts.OnMouseWheel then break end
    target = target.parent
  end
  if not target then error("wheel: nothing there listens to the mouse wheel (EnableMouseWheel(true) and OnMouseWheel)", 2) end
  if not onScreen(o) then error("wheel: the frame is not visible", 2) end
  run(target, "OnMouseWheel", delta)
  return target
end

return F
