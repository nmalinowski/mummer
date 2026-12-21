local _, ns = ...

-- The prompter: a small card over the world for the play the player is in (Core/Stage.lua). It
-- shows the play's name and how it stands, the line before, the line now and the next few (the
-- player's own marked), and when the player's line comes. The director's buttons: Places (a
-- countdown, then the curtain goes up), Start / Pause / Go on, Back, Skip and Scenes (a jump to
-- one of the play's headings). Everyone's: Cue again
-- (when their waiting line was dropped), Company (the Stage view) and Leave or End. With no play
-- but an offer from the group, it asks whether to join, and as which role. A drag moves it (the
-- place is kept); its close button hides it until the next play or offer. Built on first use.
local Prompter = {}
local UI = ns.UI
local Theme = ns.Theme
local Guard = ns.Guard
local L = ns.L

local WIDTH = 380
local BEFORE, AFTER = 1, 3   -- rows shown before and after the one the play is at
local TEXT_MAX = 140          -- bytes of a row shown; the rest is cut with "..."
local DEFAULT_TOP = 200
local DRAG_MIN = 3

local P   -- the card's parts, once built
local hidden = false          -- closed by the player until the next play or offer
local offerRole               -- the role index chosen to ask for in the offer shown

local function script(frame, name, fn, label)
  frame:SetScript(name, Guard.wrap(fn, label))
end

local function inert(s) return ns.ScenePage.inert(s) end

local function shorten(text)
  text = tostring(text or "")
  if #text <= TEXT_MAX then return text end
  return ns.Schema.cut(text, TEXT_MAX) .. "..."
end

-- A row of the play as the prompter shows it.
local function rowText(session, i)
  local row = session.play.rows[i]
  if not row then return "" end
  if row.k == "h" then return L("STAGE_ROW_HEADING", inert(shorten(row.t))) end
  if row.k == "d" then return L("STAGE_ROW_DIRECTION", inert(shorten(row.t))) end
  local text = inert(shorten(row.t))
  if row.c == "EMOTE" then text = L("STAGE_ROW_EMOTE", text) elseif row.c == "YELL" then text = L("STAGE_ROW_YELL", text) end
  local line = L("STAGE_ROW_LINE", inert(ns.Stage.roleName(row.r)), text)
  if ns.Stage.ownerOf(i) == ns.Comm.me() then line = L("STAGE_ROW_MINE", line) end
  return line
end

local function statusText(session)
  if session.state == "ended" then return L.STAGE_STATUS_ENDED end
  if session.state == "casting" then
    return session.isDirector and L.STAGE_STATUS_CASTING_DIRECTOR or L.STAGE_STATUS_CASTING
  end
  if session.state == "places" then return L("STAGE_STATUS_PLACES", ns.Stage.placesLeft() or 0) end
  if session.state == "paused" then return L.STAGE_STATUS_PAUSED end
  if not session.play then
    local got, total = ns.Comm.progress(session.director, "play")
    return got and L("STAGE_STATUS_RECEIVING", got, total) or L.STAGE_STATUS_WAITING_PLAY
  end
  if session.dropped and session.dropped == session.at then return L.STAGE_STATUS_DROPPED end
  local untilMine = ns.Stage.linesUntilMine()
  if untilMine == 0 then
    if ns.Store.settings().speakKey then return L.STAGE_STATUS_YOUR_LINE_KEY end
    return L.STAGE_STATUS_YOUR_LINE
  end
  local owner = ns.Stage.ownerOf(session.at)
  local waiting = owner and L("STAGE_STATUS_WAITING_FOR", ns.Comm.shortName(owner)) or nil
  if untilMine then
    local soon = L("STAGE_STATUS_YOURS_IN", untilMine)
    return waiting and (waiting .. "  " .. soon) or soon
  end
  return waiting or L.STAGE_STATUS_NO_MORE_LINES
end

local function subText(session)
  local who = session.rehearsal and L.STAGE_REHEARSAL or L("STAGE_DIRECTED_BY", ns.Comm.shortName(session.director))
  local mine = ns.Stage.myRoles()
  if #mine == 0 then return who end
  local names = {}
  for _, index in ipairs(mine) do names[#names + 1] = inert(ns.Stage.roleName(index)) end
  return L("STAGE_SUB_ROLES", who, table.concat(names, ", "))
end

----------------------------------------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------------------------------------

local function placeAt(label, x, y)
  label.frame:ClearAllPoints()
  label.frame:SetPoint("TOPLEFT", P.frame, "TOPLEFT", x, -y)
  return y + label.frame:GetHeight()
end

-- Lay the shown buttons in rows from x at y, starting a new row where one would pass the card's
-- inner edge; returns how far down they reach.
local function buttonRow(buttons, x, y, gap)
  local row = Theme.metric("row")
  local left, right = x, WIDTH - Theme.metric("pad")
  local shownAny = false
  for _, button in ipairs(buttons) do
    if button.frame:IsShown() then
      local width = button.frame:GetWidth()
      if shownAny and x + width > right then x, y = left, y + row + gap end
      button.frame:ClearAllPoints()
      button.frame:SetPoint("TOPLEFT", P.frame, "TOPLEFT", x, -y)
      x = x + width + gap
      shownAny = true
    end
  end
  return shownAny and (y + row) or y
end

local function layout()
  local pad, gap = Theme.metric("pad"), Theme.metric("gap")
  local inner = WIDTH - 2 * pad
  P.title:setWidth(inner - Theme.metric("row") - gap)
  P.sub:setWidth(inner)
  P.status:setWidth(inner)
  P.offerText:setWidth(inner)
  for _, label in ipairs(P.rows) do label:setWidth(inner) end
  P.close.frame:ClearAllPoints()
  P.close.frame:SetPoint("TOPRIGHT", P.frame, "TOPRIGHT", -pad / 2, -pad / 2)
  local y = placeAt(P.title, pad, pad) + gap / 2
  y = placeAt(P.sub, pad, y) + gap
  if P.mode == "offer" then
    y = placeAt(P.offerText, pad, y) + gap
    P.offerRole.frame:ClearAllPoints()
    P.offerRole.frame:SetPoint("TOPLEFT", P.frame, "TOPLEFT", pad, -y)
    y = y + Theme.metric("row") + gap
    y = buttonRow({ P.join, P.notNow }, pad, y, gap) + pad
  else
    for _, label in ipairs(P.rows) do
      if label.frame:IsShown() then y = placeAt(label, pad, y) + gap / 2 end
    end
    y = y + gap / 2
    y = placeAt(P.status, pad, y) + gap
    y = buttonRow({ P.places, P.startPause, P.back, P.skip, P.scenes, P.cueAgain }, pad, y, gap)
    y = y + gap
    y = buttonRow({ P.company, P.leave }, pad, y, gap) + pad
  end
  P.frame:SetSize(WIDTH, y)
end

local function place()
  local at = ns.Store.settings().stagePrompterAt
  P.frame:ClearAllPoints()
  if at then P.frame:SetPoint("CENTER", UIParent, "BOTTOMLEFT", at.x, at.y)
  else P.frame:SetPoint("TOP", UIParent, "TOP", 0, -DEFAULT_TOP) end
end

----------------------------------------------------------------------------------------------------
-- Painting
----------------------------------------------------------------------------------------------------

local function offerOptions(offer)
  local options = { { value = 0, text = L.STAGE_ANY_ROLE } }
  for i, name in ipairs(offer.roles) do options[#options + 1] = { value = i, text = inert(name) } end
  return options
end

local function paintOffer(offer)
  P.mode = "offer"
  P.offer = offer
  P.title:setText(inert(offer.name))
  P.sub:setText(L("STAGE_OFFER_FROM", ns.Comm.shortName(offer.director)))
  P.offerText:setText(L("STAGE_OFFER_TEXT", offer.count, #offer.roles))
  if not (offerRole and offer.roles[offerRole]) then offerRole = nil end
  P.offerRole:setOptions(offerOptions(offer))
  P.offerRole:set(offerRole or 0)
  P.offerText.frame:Show(); P.offerRole.frame:Show(); P.join.frame:Show(); P.notNow.frame:Show()
  for _, label in ipairs(P.rows) do label.frame:Hide() end
  for _, b in ipairs({ P.places, P.startPause, P.back, P.skip, P.scenes, P.cueAgain, P.company, P.leave }) do b.frame:Hide() end
  P.status.frame:Hide()
end

local function paintSession(session)
  P.mode = "session"
  P.title:setText(inert(session.name))
  P.sub:setText(subText(session))
  P.offerText.frame:Hide(); P.offerRole.frame:Hide(); P.join.frame:Hide(); P.notNow.frame:Hide()
  local first = session.at - BEFORE
  for n, label in ipairs(P.rows) do
    local i = first + n - 1
    local has = session.play and session.play.rows[i] ~= nil
    label.frame:SetShown(has)
    if has then
      label:setText(rowText(session, i))
      label:setColor(i == session.at and (ns.Stage.ownerOf(i) == ns.Comm.me() and "accent" or "ink") or "muted")
    end
  end
  P.status.frame:Show()
  P.status:setText(statusText(session))
  local directing = session.isDirector and session.state ~= "ended"
  P.places.frame:SetShown(directing and session.state == "casting" and not session.rehearsal)
  P.startPause.frame:SetShown(directing or (session.isDirector and session.state == "ended"))
  if session.state == "playing" then P.startPause:setText(L.STAGE_PAUSE)
  elseif session.state == "paused" then P.startPause:setText(L.STAGE_GO_ON)
  elseif session.state == "ended" then P.startPause:setText(L.STAGE_FROM_TOP)
  else P.startPause:setText(L.STAGE_START) end
  P.back.frame:SetShown(directing)
  P.skip.frame:SetShown(directing)
  P.scenes.frame:SetShown(directing and session.play ~= nil and #ns.Play.headings(session.play) > 1)
  P.cueAgain.frame:SetShown(session.dropped ~= nil and session.dropped == session.at and session.state == "playing")
  P.company.frame:Show()
  P.leave.frame:Show()
  P.leave:setText(session.isDirector and (session.rehearsal and L.STAGE_STOP_REHEARSAL or L.STAGE_END_PLAY) or L.STAGE_LEAVE)
end

local function paint()
  if not P then return end
  local session = ns.Stage.current()
  local offer = not session and ns.Stage.offers()[1] or nil
  if hidden or not (session or offer) then P.frame:Hide() return end
  if session then paintSession(session) else paintOffer(offer) end
  layout()
  if not P.frame:IsShown() then place() end
  P.frame:Show()
end

local function startPause()
  local session = ns.Stage.current()
  if not session then return end
  if session.state == "playing" then ns.Stage.pause() else ns.Stage.start() end
end

-- The director's menu of the play's scenes (its headings): a click goes there.
local function scenesMenu()
  local session = ns.Stage.current()
  if not (session and session.play) then return end
  local items = {}
  for _, heading in ipairs(ns.Play.headings(session.play)) do
    local index = heading.index
    items[#items + 1] = { text = inert(heading.text), checked = ns.Play.headingBefore(session.play, session.at) == index,
      onClick = function() ns.Stage.jump(index) end }
  end
  UI.Menu.open(P.scenes.frame, items)
end

local function leave()
  local session = ns.Stage.current()
  if not session then return end
  if session.isDirector and not session.rehearsal and session.state ~= "ended" then
    UI.Confirm(L("STAGE_END_CONFIRM", inert(session.name)), L.STAGE_END_PLAY, function() ns.Stage.leave() end)
  else
    ns.Stage.leave()
  end
end

local function build()
  P = { rows = {} }
  local panel = UI.Panel(UIParent, { kind = "popup" })
  local frame = panel.frame
  P.frame = frame
  frame:SetFrameStrata("DIALOG")
  frame:SetMovable(true)
  if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
  frame:Hide()
  script(frame, "OnMouseDown", function(_, button)
    if button ~= "LeftButton" then return end
    P.from = { frame:GetCenter() }
    frame:StartMoving()
  end, "Prompter.drag")
  script(frame, "OnMouseUp", function()
    frame:StopMovingOrSizing()
    local x, y = frame:GetCenter()
    local from = P.from or {}
    P.from = nil
    if x and from[1] and (math.abs(x - from[1]) > DRAG_MIN or math.abs(y - from[2]) > DRAG_MIN) then
      ns.Store.setStagePrompterAt(x, y)
    end
    place()
  end, "Prompter.drop")
  P.title = UI.Label(frame, { font = "head", color = "accent" })
  P.sub = UI.Label(frame, { font = "small", color = "muted", wrap = true })
  P.close = UI.IconButton(frame, { glyph = L.GLYPH_CLOSE, tooltip = L.STAGE_PROMPTER_CLOSE_TIP,
    onClick = function() Prompter.hide() end })
  for n = 1, BEFORE + 1 + AFTER do P.rows[n] = UI.Label(frame, { wrap = true }) end
  P.status = UI.Label(frame, { font = "small", color = "accent", wrap = true })
  P.offerText = UI.Label(frame, { wrap = true })
  P.offerRole = UI.Dropdown(frame, { options = { { value = 0, text = L.STAGE_ANY_ROLE } },
    onChange = function(value) offerRole = value ~= 0 and value or nil end })
  P.join = UI.Button(frame, { kind = "primary", text = L.STAGE_JOIN, onClick = function()
    local offer = P.offer
    if not offer then return end
    local wanted = offerRole and offer.roles[offerRole] or nil
    offerRole = nil
    local ok, err = ns.Stage.join(offer.id, wanted)
    if not ok then print(err) end
  end })
  P.notNow = UI.Button(frame, { kind = "plain", text = L.STAGE_NOT_NOW, onClick = function()
    if P.offer then ns.Stage.dismissOffer(P.offer.id) end
  end })
  P.places = UI.Button(frame, { kind = "plain", text = L.STAGE_PLACES, tooltip = L.STAGE_PLACES_TIP,
    onClick = function() ns.Stage.places() end })
  P.startPause = UI.Button(frame, { kind = "primary", text = L.STAGE_START, onClick = startPause })
  P.back = UI.Button(frame, { kind = "plain", text = L.STAGE_BACK, tooltip = L.STAGE_BACK_TIP, onClick = function() ns.Stage.back() end })
  P.skip = UI.Button(frame, { kind = "plain", text = L.STAGE_SKIP, tooltip = L.STAGE_SKIP_TIP, onClick = function() ns.Stage.skip() end })
  P.scenes = UI.Button(frame, { kind = "plain", text = L.STAGE_SCENES, tooltip = L.STAGE_SCENES_TIP, onClick = scenesMenu })
  P.cueAgain = UI.Button(frame, { kind = "primary", text = L.STAGE_CUE_AGAIN, tooltip = L.STAGE_CUE_AGAIN_TIP,
    onClick = function() ns.Stage.cueAgain() end })
  P.company = UI.Button(frame, { kind = "plain", text = L.STAGE_COMPANY_BUTTON, onClick = function()
    ns.Window.open("stage", "company")
  end })
  P.leave = UI.Button(frame, { kind = "danger", text = L.STAGE_LEAVE, onClick = leave })
  UI.restyle(function() if P.frame:IsShown() then layout() end end)
  -- The places countdown and a play arriving piece by piece change what the card says each second.
  ns.Client.every(1, function()
    if not (P.frame:IsShown() and P.mode == "session") then return end
    local session = ns.Stage.current()
    if session and (session.state == "places" or not session.play) then P.status:setText(statusText(session)) end
  end)
end

-- Show the prompter (it stays hidden when there is neither a play nor an offer).
function Prompter.show()
  hidden = false
  if not P then build() end
  paint()
end

function Prompter.hide()
  hidden = true
  if P then P.frame:Hide() end
end

function Prompter.toggle()
  if P and P.frame:IsShown() then Prompter.hide() else Prompter.show() end
end

Mummer_Prompter = Guard.wrap(function() Prompter.toggle() end, "Mummer_Prompter")

function Prompter.isShown() return P ~= nil and P.frame:IsShown() end

-- The card's parts, or nil before it was first shown (for tests).
function Prompter.parts() return P end

ns.Bus.on("stage.changed", function(what)
  -- A new play or a new offer brings the card back even after it was closed.
  if what == "start" or what == "offer" then hidden = false end
  if not P then
    if hidden then return end
    if not (ns.Stage.current() or ns.Stage.offers()[1]) then return end
    build()
  end
  paint()
end)

ns.Prompter = Prompter
