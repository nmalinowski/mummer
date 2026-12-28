local _, ns = ...

-- The scene page's lower sections: When (the scene's moments, one row each: a dot that switches the
-- moment on and off and fills when it spoke in the last few seconds, its sentence, and the timing
-- in force), On the wheel (where the scene is pinned and when the wheel suggests it) and the
-- "just now" strip (the latest log entry for the scene). A click on a moment's row opens the
-- moment editor (UI/MomentEditor.lua). Row frames are made once and used again. Lua 5.1 only.
local When = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L
local Page = ns.ScenePage

local SPOKE_SECONDS = 10       -- the dot stays filled this long after the moment spoke
local DOT = 10
local ROW_PAD = 3
local TAG_PAD = 4
local MIN_SENTENCE_W = 140     -- narrower than this, the timing goes under the sentence
local DOTS_EVERY = 1           -- seconds between checks of the dots while the page is up
local STRIP_EVERY = 5          -- seconds between redraws of "2 min ago"
local SPOKE = { said = true, primed = true }
local WHEEL_SLOTS = 8
local UNRANKED = 1000          -- an add-menu group not in GROUPS sorts after those that are

-- The groups of the add menu in this order; a group not listed comes after them.
local GROUPS = { "combat", "spell", "gather", "target", "social", "travel", "self", "world", "progress" }
-- The words for the tags the wheel's suggestions read, in this order.
local TAGS = { "combat", "hostileTarget", "friendlyTarget", "playerTarget", "npcTarget", "grouped", "rest",
               "mounted", "dead" }

local sceneId
local frame
local rows = {}
When.rows = rows

local function script(f, name, fn, label)
  f:SetScript(name, Guard.wrap(fn, label))
end

local function fontSize(object)
  local _, size = object:GetFont()
  return size or 12
end

-- Call fn every so many seconds while owner is shown.
local function every(owner, seconds, fn, label)
  local elapsed = 0
  script(owner, "OnUpdate", function(_, dt)
    elapsed = elapsed + (dt or 0)
    if elapsed >= seconds then
      elapsed = 0
      fn()
    end
  end, label)
end

local inert = Page.inert

local function shownScene() return sceneId and ns.Store.scene(sceneId) or nil end

-- The moment-type defs this client has, by type.
local function availableTypes()
  local set = {}
  for _, def in ipairs(ns.Moments.types()) do set[def.type] = def end
  return set
end

-- The def of a moment type this client has, or nil.
function When.available(momentType)
  return availableTypes()[momentType]
end

-- The timing in force for a moment as words ("40% · once per 30s", "always"), and the name of the
-- pacing preset that overrides the moment's own numbers (nil when they are its own).
function When.timing(moment, def)
  local chance, cooldown = ns.Pacing.timing(moment, def)
  chance = math.floor((tonumber(chance) or 0) + 0.5)
  cooldown = math.floor((tonumber(cooldown) or 0) + 0.5)
  local text
  if chance >= 100 and cooldown <= 0 then text = L.TIMING_ALWAYS
  elseif chance >= 100 then text = L("TIMING_COOLDOWN", cooldown)
  elseif cooldown <= 0 then text = L("TIMING_CHANCE", chance)
  else text = L("TIMING_BOTH", chance, cooldown) end
  if moment.icOnly == false then text = L("TIMING_ANY_STATE", text) end
  local preset = ns.Pacing.current()
  local row = not moment.pinned and def and def.family and ns.Pacing.presets[preset]
  if row and row[def.family] then return text, preset end
  return text, nil
end

-- The ids of the moments that said (or readied) a line in the last SPOKE_SECONDS, as a set.
local function spokeRecently()
  local set, now = {}, GetTime()
  ns.Log.newest(function(entry)
    if now - (entry.at or 0) >= SPOKE_SECONDS then return true end
    if entry.momentId and SPOKE[entry.outcome] then set[entry.momentId] = true end
  end)
  return set
end

----------------------------------------------------------------------------------------------------
-- Rows
----------------------------------------------------------------------------------------------------

local function findMoment(id)
  for _, moment in ipairs(ns.Store.voice().moments) do
    if moment.id == id then return moment end
  end
  return nil
end

local function deleteMoment(id)
  local moment = findMoment(id)
  if not moment then return end
  local def = When.available(moment.type)
  local what = def and def.sentence(moment.filters) or L.MOMENT_UNAVAILABLE
  Page.lastConfirm = UI.Confirm(L("MOMENT_DELETE_Q", inert(what)), L.DELETE, function()
    if ns.MomentEditor and ns.MomentEditor.momentId() == id then ns.MomentEditor.close() end
    ns.Store.deleteMoment(id)
  end)
end

local function paintDot(dot, enabled, spoke)
  UI.fillColor(dot.ring, enabled and "accent" or "muted")
  UI.fillColor(dot.hole, "page")
  UI.fillColor(dot.fill, enabled and "accent" or "muted")
  dot.fill:SetShown(spoke and true or false)
end

local function newRow(i)
  local row = CreateFrame("Button", nil, frame)
  row:RegisterForClicks("LeftButtonUp")
  row.stripe = row:CreateTexture(nil, "BACKGROUND")
  row.stripe:SetAllPoints(row)
  local dot = CreateFrame("Button", nil, row)
  row.dot = dot
  dot:SetSize(DOT, DOT)
  dot.ring = dot:CreateTexture(nil, "BORDER")
  dot.ring:SetAllPoints(dot)
  dot.hole = dot:CreateTexture(nil, "ARTWORK")
  dot.hole:SetPoint("TOPLEFT", dot, "TOPLEFT", 2, -2)
  dot.hole:SetPoint("BOTTOMRIGHT", dot, "BOTTOMRIGHT", -2, 2)
  dot.fill = dot:CreateTexture(nil, "OVERLAY")
  dot.fill:SetPoint("TOPLEFT", dot, "TOPLEFT", 2, -2)
  dot.fill:SetPoint("BOTTOMRIGHT", dot, "BOTTOMRIGHT", -2, 2)
  UI.Tooltip.attach(dot, L.MOMENT_DOT_TIP)
  script(dot, "OnClick", function()
    local moment = row.momentId and findMoment(row.momentId)
    if moment then ns.Store.updateMoment(moment.id, { enabled = not moment.enabled }) end
  end, "When.dot")
  row.sentence = row:CreateFontString(nil, "OVERLAY")
  row.sentence:SetJustifyH("LEFT")
  row.sentence:SetJustifyV("TOP")
  row.sentence:SetWordWrap(true)
  if row.sentence.SetNonSpaceWrap then row.sentence:SetNonSpaceWrap(true) end
  row.timing = row:CreateFontString(nil, "OVERLAY")
  row.timing:SetWordWrap(false)
  row.timing:SetJustifyH("RIGHT")
  local tag = { frame = CreateFrame("Frame", nil, row) }
  row.tag = tag
  tag.border = UI.border(tag.frame, "accent", "page", nil, 1)
  tag.text = tag.frame:CreateFontString(nil, "OVERLAY")
  tag.text:SetWordWrap(false)
  tag.text:SetPoint("CENTER", tag.frame, "CENTER", 0, 0)
  UI.Tooltip.attach(tag.frame, function()
    return row.preset and L("PRESET_TAG_TIP", L["PACING_NAME_" .. row.preset]) or nil
  end)
  row.delete = UI.IconButton(row, { glyph = L.GLYPH_DELETE, color = "danger", tooltip = L.MOMENT_DELETE_TIP,
    onClick = function() if row.momentId then deleteMoment(row.momentId) end end })
  script(row, "OnClick", function()
    if row.momentId and not row.unavailable and ns.MomentEditor then ns.MomentEditor.open(row.momentId) end
  end, "When.row")
  UI.Tooltip.attach(row, function() return row.unavailable and L.MOMENT_UNAVAILABLE_TIP or L.MOMENT_ROW_TIP end)
  rows[i] = row
  return row
end

-- Fill and place row for moment in width at y; returns its height.
local function layoutRow(row, moment, def, index, width, y, spoke)
  local gap, rowH = Theme.metric("gap"), Theme.metric("row")
  row.momentId = moment.id
  row.momentEnabled = moment.enabled
  row.dotSpoke = spoke and true or false
  row.unavailable = def == nil
  UI.font(row.sentence, "body")
  UI.font(row.timing, "small")
  UI.font(row.tag.text, "small")
  row.sentence:SetTextColor(Theme.color(moment.enabled and def and "ink" or "muted"))
  row.timing:SetTextColor(Theme.color("muted"))
  row.tag.text:SetTextColor(Theme.color("accent"))
  if index % 2 == 1 then UI.fillColor(row.stripe, "stripe"); row.stripe:Show() else row.stripe:Hide() end
  paintDot(row.dot, moment.enabled, spoke)
  row.dot:SetShown(def ~= nil)

  -- What goes on the right: the timing and the preset's tag, or for an unknown type the delete button.
  local rightW, preset = 0, nil
  if def then
    local text
    text, preset = When.timing(moment, def)
    row.timing:SetText(text)
    row.timing:Show()
    rightW = row.timing:GetStringWidth() or 0
    if preset then
      row.tag.text:SetText(L["PACING_NAME_" .. preset])
      row.tag.frame:SetSize((row.tag.text:GetStringWidth() or 0) + 2 * TAG_PAD, fontSize(row.tag.text) + 4)
      rightW = rightW + gap + row.tag.frame:GetWidth()
    end
    row.delete.frame:Hide()
  else
    row.timing:Hide()
    row.delete.frame:Show()
    rightW = row.delete.frame:GetWidth()
  end
  row.preset = preset
  row.tag.frame:SetShown(preset ~= nil)

  local size = fontSize(row.sentence)
  local inset = math.max(0, (rowH - size) / 2)
  local left = DOT + gap
  local textW = width - left - gap - rightW
  local below = textW < MIN_SENTENCE_W   -- too narrow: the timing goes on a line of its own
  if below then textW = width - left end
  row.sentence:ClearAllPoints()
  row.sentence:SetPoint("TOPLEFT", row, "TOPLEFT", left, -inset)
  row.sentence:SetWidth(math.max(1, textW))
  row.sentence:SetHeight(0)
  row.sentence:SetText(def and inert(def.sentence(moment.filters)) or L.MOMENT_UNAVAILABLE)
  local textH = math.max(size, row.sentence:GetStringHeight() or size)
  row.sentence:SetHeight(textH)
  local height = math.max(rowH, textH + 2 * inset)

  local rightTop = -math.max(0, (rowH - fontSize(row.timing)) / 2)
  if below then rightTop = -(height + math.max(0, (rowH - fontSize(row.timing)) / 2)); height = height + rowH end
  row.dot:ClearAllPoints()
  row.dot:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -(rowH - DOT) / 2)
  row.timing:ClearAllPoints()
  row.timing:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, rightTop)
  row.tag.frame:ClearAllPoints()
  row.tag.frame:SetPoint("RIGHT", row.timing, "LEFT", -gap, 0)
  row.delete.frame:ClearAllPoints()
  row.delete.frame:SetPoint("TOPRIGHT", row, "TOPRIGHT", 0, 0)

  height = height + ROW_PAD
  row:ClearAllPoints()
  row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
  row:SetSize(width, height)
  row.top = y
  row:Show()
  return height
end

-- The row showing the moment with this id, or nil.
function When.rowFor(momentId)
  for _, row in ipairs(rows) do
    if row:IsShown() and row.momentId == momentId then return row end
  end
  return nil
end

-- Fill or empty the dots for what spoke in the last few seconds.
function When.updateDots()
  if not (frame and frame:IsVisible()) then return end
  local spoke = spokeRecently()
  for _, row in ipairs(rows) do
    if row:IsShown() and row.momentId and not row.unavailable then
      local spokeNow = spoke[row.momentId] and true or false
      if spokeNow ~= row.dotSpoke then
        row.dotSpoke = spokeNow
        paintDot(row.dot, row.momentEnabled, spokeNow)
      end
    end
  end
end

----------------------------------------------------------------------------------------------------
-- Adding
----------------------------------------------------------------------------------------------------

-- Add a moment of this type to the scene shown, with its filters at their defaults, and open its
-- editor. Returns the moment, or nil.
function When.addMoment(momentType)
  local def = When.available(momentType)
  local id = sceneId
  if not (def and id and ns.Store.scene(id)) then return nil end
  local filters = {}
  for _, filter in ipairs(def.filters or {}) do filters[filter.key] = filter.default end
  local moment = ns.Store.addMoment(momentType, id, filters)
  if moment and ns.MomentEditor then ns.MomentEditor.open(moment.id) end
  return moment
end

local function addMenu()
  local byGroup, groups = {}, {}
  for _, def in ipairs(ns.Moments.types()) do
    local group = def.group or "other"
    if not byGroup[group] then byGroup[group] = {}; groups[#groups + 1] = group end
    local momentType = def.type
    local list = byGroup[group]
    list[#list + 1] = { text = L[def.label], onClick = function() When.addMoment(momentType) end }
  end
  local rank = {}
  for i, group in ipairs(GROUPS) do rank[group] = i end
  table.sort(groups, function(a, b)
    local rankA, rankB = rank[a] or UNRANKED, rank[b] or UNRANKED
    if rankA ~= rankB then return rankA < rankB end
    return a < b
  end)
  local items = {}
  for _, group in ipairs(groups) do
    items[#items + 1] = { text = L["MOMENT_GROUP_" .. group], submenu = byGroup[group] }
  end
  UI.Menu.open(When.addButton.frame, items)
end

-- Open the menu of moment types to add one to the scene shown.
function When.add()
  if not shownScene() then return end
  addMenu()
end

----------------------------------------------------------------------------------------------------
-- The When section
----------------------------------------------------------------------------------------------------

local function refresh(scene, changed)
  if changed or scene.id ~= sceneId then
    sceneId = scene.id
    When.phrase:set("")
    When.answer:set(scene.id)
    When.afterScene:set(true)
    if ns.MomentEditor then ns.MomentEditor.close() end
  end
  if ns.MomentEditor then ns.MomentEditor.check() end
end

local function addReply()
  local replies, err = ns.Store.addReply(sceneId, When.phrase:get(), When.answer:get(), When.afterScene:get())
  if not replies then print(err) return end
  When.phrase:set("")
end

local function layoutReplies(scene, width, y, gap)
  local W = When
  if not ns.Store.scene(W.answer:get()) then W.answer:set(scene.id) else W.answer:paint() end
  y = y + gap
  y = y + Page.flow(frame, { W.replyHeading }, width, y, gap) + gap
  y = y + Page.flow(frame, { W.phrase, W.answer, W.afterScene, W.addReply }, width, y, gap) + gap
  local count = 0
  for i, rule in ipairs(scene.replies or {}) do
    local target = ns.Store.scene(rule.sceneId)
    if target then
      count = count + 1
      local row = W.replyRows[count]
      if not row then
        row = { label = UI.Label(frame, { wrap = true }) }
        row.remove = UI.Button(frame, { text = L.DELETE, kind = "plain",
          onClick = function() ns.Store.removeReply(sceneId, row.index) end })
        W.replyRows[count] = row
      end
      row.index = i
      row.label:setWidth(math.max(1, width - row.remove.frame:GetWidth() - gap))
      row.label:setText(L(rule.afterScene and "REPLY_TIMED" or "REPLY_GLOBAL", inert(rule.match), inert(target.name)))
      row.label.frame:Show()
      row.remove.frame:Show()
      y = y + Page.flow(frame, { row.label, row.remove }, width, y, gap) + gap
    end
  end
  for i = count + 1, #W.replyRows do
    W.replyRows[i].label.frame:Hide()
    W.replyRows[i].remove.frame:Hide()
  end
  return y
end

local function layout(width)
  local scene = shownScene()
  if not scene then return 1 end
  local gap, rowH = Theme.metric("gap"), Theme.metric("row")
  local addW = When.addButton.frame:GetWidth()
  When.addButton.frame:ClearAllPoints()
  When.addButton.frame:SetPoint("TOPRIGHT", frame, "TOPRIGHT", 0, 0)
  When.heading:setWidth(math.max(1, width - addW - 2 * gap))
  When.heading.frame:ClearAllPoints()
  When.heading.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -math.max(0, (rowH - When.heading.frame:GetHeight()) / 2))
  local y = rowH + gap

  local defs, spoke = availableTypes(), spokeRecently()
  local used, gesture = 0, false
  for i, moment in ipairs(ns.Store.momentsFor(scene.id)) do
    if moment.type == "social.gesture" then gesture = true end
    local row = rows[i] or newRow(i)
    y = y + layoutRow(row, moment, defs[moment.type], i, width, y, spoke[moment.id])
    used = i
  end
  for i = used + 1, #rows do rows[i]:Hide(); rows[i].momentId = nil end
  if used == 0 then
    When.empty:setWidth(width)
    When.empty.frame:ClearAllPoints()
    When.empty.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -y)
    When.empty.frame:Show()
    y = y + When.empty.frame:GetHeight()
  else
    When.empty.frame:Hide()
    y = y - gap
  end
  When.echo.frame:SetShown(gesture)
  if gesture then
    When.echo:set(scene.echoGesture)
    y = y + gap + Page.flow(frame, { When.echo }, width, y + gap, gap)
  end
  y = layoutReplies(scene, width, y, gap)
  if ns.MomentEditor then ns.MomentEditor.place() end
  return y + gap
end

local function build(parent)
  frame = CreateFrame("Frame", nil, parent)
  When.frame = frame
  When.heading = UI.Label(frame, { text = L.WHEN_HEADING, font = "head", color = "accent" })
  When.addButton = UI.Button(frame, { text = L.ADD_MOMENT, kind = "plain", tooltip = L.ADD_MOMENT_TIP,
    onClick = function() When.add() end })
  When.empty = UI.Label(frame, { text = L.WHEN_EMPTY, color = "muted", wrap = true })
  When.empty.frame:Hide()
  When.echo = UI.Check(frame, { label = L.GESTURE_ECHO, tooltip = L.GESTURE_ECHO_TIP,
    onChange = function(value) ns.Store.updateScene(sceneId, { echoGesture = value }) end })
  When.replyRows = {}
  When.replyHeading = UI.Label(frame, { text = L.REPLY_HEADING, font = "head", color = "accent" })
  When.phrase = UI.Edit(frame, { width = 150, maxBytes = ns.Schema.MAX_REPLY_MATCH, placeholder = L.REPLY_PHRASE,
    onEnter = addReply })
  When.answer = UI.Dropdown(frame, { width = 160, options = function()
    local options = {}
    for i, scene in ipairs(ns.Store.voice().scenes) do options[i] = { value = scene.id, text = inert(scene.name) } end
    return options
  end })
  When.afterScene = UI.Check(frame, { label = L.REPLY_AFTER, tooltip = L.REPLY_TIP })
  When.addReply = UI.Button(frame, { text = L.REPLY_ADD, kind = "plain", onClick = addReply })
  every(frame, DOTS_EVERY, function() When.updateDots() end, "When.tick")
  -- The window closing (or another view taking its place) keeps what was edited, as scrolling the
  -- row away does; Escape in the editor is the way to give it up.
  script(frame, "OnHide", function() if ns.MomentEditor then ns.MomentEditor.commit() end end, "When.hide")
  -- The editor hangs beside its row: it follows when the page scrolls, and closes (keeping what
  -- was edited) once the row has left the page's view.
  if Page.scroll then
    Page.scroll:HookScript("OnVerticalScroll", Guard.wrap(function()
      if ns.MomentEditor then ns.MomentEditor.scrolled() end
    end, "When.scroll"))
  end
  When.part = { frame = frame, refresh = refresh, layout = layout }
  return When.part
end

----------------------------------------------------------------------------------------------------
-- On the wheel
----------------------------------------------------------------------------------------------------

local OnWheel = {}
When.wheel = OnWheel

local function pinnedLines(scene)
  local out = {}
  local wheel = ns.Store.voice().wheel
  for pageIndex, page in ipairs(wheel and wheel.pages or {}) do
    for slot = 1, WHEEL_SLOTS do
      local held = page[slot]
      if type(held) == "table" and held.kind == "scene" and held.id == scene.id then
        out[#out + 1] = L("WHEEL_PINNED", pageIndex, slot)
      end
    end
  end
  if #out == 0 then out[1] = L.WHEEL_NOT_ON end
  return out
end

local function suggestedLine(scene)
  local tags = ns.Suggest and ns.Suggest.sceneTags(scene) or {}
  local words = {}
  for _, tag in ipairs(TAGS) do
    if tags[tag] then words[#words + 1] = L["TAG_" .. tag] end
  end
  if #words == 0 then return L.SUGGESTED_NEVER end
  return L("SUGGESTED_WHEN", table.concat(words, L.LIST_SEPARATOR))
end

local function wheelRefresh(scene)
  OnWheel.lines = pinnedLines(scene)
  OnWheel.suggestedText = suggestedLine(scene)
end

local function wheelLayout(width)
  local gap, rowH = Theme.metric("gap"), Theme.metric("row")
  local f = OnWheel.frame
  local changeW = OnWheel.change.frame:GetWidth()
  OnWheel.change.frame:ClearAllPoints()
  OnWheel.change.frame:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  OnWheel.heading:setWidth(math.max(1, width - changeW - 2 * gap))
  OnWheel.heading.frame:ClearAllPoints()
  OnWheel.heading.frame:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -math.max(0, (rowH - OnWheel.heading.frame:GetHeight()) / 2))
  local y = rowH + gap
  for i, text in ipairs(OnWheel.lines or {}) do
    local label = OnWheel.pins[i]
    if not label then
      label = UI.Label(f, { wrap = true })
      OnWheel.pins[i] = label
    end
    label:setWidth(width)
    label:setText(text)
    label.frame:ClearAllPoints()
    label.frame:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
    label.frame:Show()
    y = y + label.frame:GetHeight() + gap
  end
  for i = #(OnWheel.lines or {}) + 1, #OnWheel.pins do OnWheel.pins[i].frame:Hide() end
  OnWheel.suggested:setWidth(width)
  OnWheel.suggested:setText(OnWheel.suggestedText or "")
  OnWheel.suggested.frame:ClearAllPoints()
  OnWheel.suggested.frame:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -y)
  return y + OnWheel.suggested.frame:GetHeight()
end

local function wheelBuild(parent)
  local f = CreateFrame("Frame", nil, parent)
  OnWheel.frame = f
  OnWheel.heading = UI.Label(f, { text = L.WHEEL_HEADING, font = "head", color = "accent" })
  OnWheel.change = UI.Button(f, { text = L.WHEEL_CHANGE, kind = "plain", tooltip = L.WHEEL_CHANGE_TIP,
    onClick = function() ns.Window.open("wheel") end })
  OnWheel.pins = {}
  OnWheel.suggested = UI.Label(f, { color = "muted", wrap = true })
  OnWheel.part = { frame = f, refresh = wheelRefresh, layout = wheelLayout, change = OnWheel.change }
  return OnWheel.part
end

----------------------------------------------------------------------------------------------------
-- Just now
----------------------------------------------------------------------------------------------------

local Strip = {}
When.strip = Strip

local function stripText()
  local entry = sceneId and ns.Log.latestFor(sceneId)
  if not entry then return L.JUST_NOW_NONE end
  return L("JUST_NOW", Page.ago(entry.at), inert(ns.Log.describe(entry)))
end

-- Write the strip again; the page is laid out again only when its height changed.
function When.updateStrip()
  if not Strip.frame then return end
  local before = Strip.label.frame:GetHeight()
  Strip.label:setText(stripText())
  if Strip.frame:IsVisible() and math.abs(Strip.label.frame:GetHeight() - before) > 0.01 then Page.layout() end
end

local function stripLayout(width)
  local inset = Theme.metric("gap")
  Strip.label:setWidth(math.max(1, width - 2 * inset))
  Strip.label:setText(stripText())
  Strip.label.frame:ClearAllPoints()
  Strip.label.frame:SetPoint("TOPLEFT", Strip.frame, "TOPLEFT", inset, -inset)
  return Strip.label.frame:GetHeight() + 2 * inset
end

local function stripBuild(parent)
  local f = CreateFrame("Frame", nil, parent)
  Strip.frame = f
  Strip.border = UI.border(f, "line", "stripe", nil, 1)
  Strip.label = UI.Label(f, { font = "small", color = "muted", wrap = true })
  every(f, STRIP_EVERY, function() When.updateStrip() end, "When.strip")
  Strip.part = { frame = f, refresh = function() end, layout = stripLayout, label = Strip.label }
  return Strip.part
end

ns.Bus.on("log.added", function(entry)
  if not sceneId or type(entry) ~= "table" or entry.sceneId ~= sceneId then return end
  if frame and frame:IsVisible() then When.updateDots() end
  if Strip.frame and Strip.frame:IsVisible() then When.updateStrip() end
end)

Page.section("when", build)
Page.section("wheel", wheelBuild)
Page.section("justnow", stripBuild)

ns.When = When
