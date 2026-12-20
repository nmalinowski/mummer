local _, ns = ...

-- A scrolling list that makes only the rows that fit and uses them again for whatever items are
-- in view. It scrolls by whole items: the item at the top always starts at the top, and a row
-- that would not fit whole at the bottom is not shown, so nothing needs clipping. Rows may differ
-- in height. Plain frames and textures only.
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard

local BAR_W, BAR_GAP = 6, 2    -- the scrollbar, and the space between it and the rows
local THUMB_MIN = 16           -- the thumb is never shorter: it has to be grabbed
local WHEEL_ROWS = 3
local SLACK = 0.01             -- a row fits if it is over by less than this (rounding)

local List = {}
List.__index = List

-- How high item index's row is.
local function heightOf(self, index)
  local height = self.rowHeight
  if type(height) == "function" then height = height(self.items[index], index, self.rowWidth) end
  if type(height) ~= "number" or height < 1 then height = Theme.metric("row") end
  return height
end

-- Row frame i, made on first use.
local function rowAt(self, i)
  local row = self.rows[i]
  if row then return row end
  row = CreateFrame("Button", nil, self.frame)
  row:Hide()
  row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  row:SetScript("OnClick", Guard.wrap(function(clicked, button)
    if self.onClick and clicked.index then self.onClick(clicked.item, clicked.index, clicked, button) end
  end, "List.click"))
  self.rows[i] = row
  if self.create then self.create(row) end
  return row
end

-- The first item that can be at the top with item last still in view: from it to last everything
-- fits. When not even last fits on its own it is the top all the same.
local function topEndingAt(self, last, viewH)
  local used, top = 0, last + 1
  while top > 1 do
    local height = heightOf(self, top - 1)
    if used + height > viewH + SLACK then break end
    used, top = used + height, top - 1
  end
  if top > last then top = last end
  return top
end

-- Hide row frames first and on, and let go of the items they showed.
local function hideRowsFrom(rows, first)
  for i = first, #rows do rows[i]:Hide(); rows[i].item, rows[i].index = nil, nil end
end

-- Size and place the scrollbar's thumb for count of n items in view, top at self.top.
local function placeThumb(self, count, n, viewH, maxTop)
  local bar, thumb = self.bar, self.thumb
  local thumbH = viewH * count / n
  if thumbH < THUMB_MIN then thumbH = THUMB_MIN end
  if thumbH > viewH then thumbH = viewH end
  local offset = (self.top - 1) / (maxTop - 1) * (viewH - thumbH)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -offset)
  thumb:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, -offset)
  thumb:SetHeight(thumbH)
end

-- Place and render the rows for the items in view, and the scrollbar.
function List:layout()
  local frame, rows, items = self.frame, self.rows, self.items
  local n = #items
  local viewW, viewH = frame:GetWidth(), frame:GetHeight()
  self.rowWidth = math.max(1, viewW - BAR_W - BAR_GAP)
  self.emptyLabel.frame:SetShown(n == 0 and self.emptyText ~= "")
  if n == 0 or viewH <= 0 then
    hideRowsFrom(rows, 1)
    self.shown, self.maxTop = 0, 1
    self.bar:Hide()
    return
  end
  local maxTop = topEndingAt(self, n, viewH)
  self.maxTop = maxTop
  if self.top > maxTop then self.top = maxTop end
  if self.top < 1 then self.top = 1 end

  local y, count, index = 0, 0, self.top
  while index <= n do
    local height = heightOf(self, index)
    if count > 0 and y + height > viewH + SLACK then break end
    count = count + 1
    local row = rowAt(self, count)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
    row:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -(BAR_W + BAR_GAP), -y)
    row:SetHeight(height)
    row.item, row.index = items[index], index
    row:Show()
    if self.render then self.render(row, items[index], index) end
    y, index = y + height, index + 1
  end
  hideRowsFrom(rows, count + 1)
  self.shown = count

  if maxTop <= 1 then
    self.bar:Hide()
    return
  end
  placeThumb(self, count, n, viewH, maxTop)
  self.bar:Show()
end

-- Show these items (an array; nil is none). The list keeps the table, not a copy: change it and
-- call refresh(). The scroll position is kept where it still makes sense.
function List:setItems(items)
  self.items = type(items) == "table" and items or {}
  self:layout()
end

-- Render again what is in view: after the items changed in place, or what a row shows did.
function List:refresh()
  self:layout()
end

-- Bring item index into view: to the top when it lies above, to the bottom when below, and no
-- move when it is in view already.
function List:scrollTo(index)
  local n = #self.items
  if n == 0 or type(index) ~= "number" then return end
  index = math.floor(index)
  if index < 1 then index = 1 elseif index > n then index = n end
  if index < self.top then
    self.top = index
  elseif index > self.top + math.max(self.shown, 1) - 1 then
    self.top = topEndingAt(self, index, self.frame:GetHeight())
  else
    return
  end
  self:layout()
end

-- Scroll by a number of items, down for a positive count.
function List:scrollBy(count)
  local top = self.top + count
  if top > self.maxTop then top = self.maxTop end
  if top < 1 then top = 1 end
  if top == self.top then return end
  self.top = top
  self:layout()
end

-- The first and last item index in view, or nil when none is.
function List:visibleRange()
  if self.shown == 0 then return nil end
  return self.top, self.top + self.shown - 1
end

local function cursorY(frame)
  local _, y = GetCursorPosition()
  local scale = frame:GetEffectiveScale()
  return y / (scale > 0 and scale or 1)
end

-- While the thumb is held: the item at the top is the one the thumb's place stands for.
local function dragTo(self)
  local bar = self.bar
  local barTop = bar:GetTop()
  if not barTop or self.maxTop <= 1 then return end
  local room = bar:GetHeight() - self.thumb:GetHeight()
  if room <= 0 then return end
  local frac = (barTop - (cursorY(bar) + self.grab)) / room
  if frac < 0 then frac = 0 elseif frac > 1 then frac = 1 end
  local top = 1 + math.floor(frac * (self.maxTop - 1) + 0.5)
  if top ~= self.top then
    self.top = top
    self:layout()
  end
end

local function stopDrag(self)
  if not self.dragging then return end
  self.dragging = false
  self.bar:SetScript("OnUpdate", nil)
end

-- A virtualised list. opts:
--   rowHeight: a number, or function(item, index, width) -> number for rows of differing height
--     (width is the width a row gets, for text that wraps); nil is the theme's row.
--   create = function(row): called once for each row frame when it is made, to give it its parts.
--     row is a Button; the list sets row.item and row.index before each render.
--   render = function(row, item, index): make the row show the item. Called again on refresh and
--     on a theme change, so it takes its colours from the theme each time.
--   onClick = function(item, index, row, mouseButton): a click on a row.
--   empty: text shown when there are no items.
-- The caller sizes and places list.frame. The mouse wheel scrolls three items; the thin bar on
-- the right shows where the view is and its thumb can be dragged.
-- Returns { frame, rows, items, bar, thumb, emptyLabel, setItems(t), refresh(), scrollTo(index),
-- scrollBy(count), visibleRange() -> first, last }.
function UI.List(parent, opts)
  opts = opts or {}
  local self = setmetatable({}, List)
  self.rowHeight, self.create, self.render, self.onClick = opts.rowHeight, opts.create, opts.render, opts.onClick
  self.emptyText = opts.empty == nil and "" or tostring(opts.empty)
  self.rows, self.items, self.top, self.shown, self.maxTop, self.rowWidth = {}, {}, 1, 0, 1, 1
  self.dragging, self.grab = false, 0

  local frame = CreateFrame("Frame", nil, parent)
  self.frame = frame
  local pad = Theme.metric("pad")
  self.emptyLabel = UI.Label(frame, { text = self.emptyText, color = "muted", wrap = true, justify = "CENTER" })
  self.emptyLabel.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", pad, -pad)
  self.emptyLabel.frame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -pad, -pad)

  local bar = CreateFrame("Frame", nil, frame)
  self.bar = bar
  bar:SetWidth(BAR_W)
  bar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  bar:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
  bar:Hide()
  local thumb = CreateFrame("Frame", nil, bar)   -- takes no mouse: the press lands on the bar
  self.thumb = thumb
  self.thumbTexture = thumb:CreateTexture(nil, "ARTWORK")
  self.thumbTexture:SetAllPoints(thumb)

  UI.restyle(function()
    UI.fillColor(self.thumbTexture, "line")
    self:layout()
  end)

  frame:SetScript("OnSizeChanged", Guard.wrap(function() self:layout() end, "List.size"))
  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", Guard.wrap(function(_, delta) self:scrollBy(-delta * WHEEL_ROWS) end, "List.wheel"))

  local dragStep = Guard.wrap(function()
    if IsMouseButtonDown and not IsMouseButtonDown("LeftButton") then stopDrag(self) return end
    dragTo(self)
  end, "List.drag")
  bar:EnableMouse(true)
  bar:SetScript("OnMouseDown", Guard.wrap(function(_, button)
    if button ~= "LeftButton" then return end
    local y, thumbTop, thumbBottom = cursorY(bar), thumb:GetTop(), thumb:GetBottom()
    if thumbTop and y <= thumbTop and y >= thumbBottom then
      self.grab = thumbTop - y              -- held where it was taken
    else
      self.grab = thumb:GetHeight() / 2     -- a press on the bar: the thumb's middle goes there
    end
    self.dragging = true
    bar:SetScript("OnUpdate", dragStep)
    dragTo(self)
  end, "List.down"))
  bar:SetScript("OnMouseUp", Guard.wrap(function() stopDrag(self) end, "List.up"))
  bar:SetScript("OnHide", Guard.wrap(function() stopDrag(self) end, "List.hide"))
  return self
end
