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
local ticker                  -- countdown or incoming script progress, only while the card is up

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
local function rowText(session, i, mine)
  local row = session.play.rows[i]
  if not row then return "" end
  if row.k == "h" then return L("STAGE_ROW_HEADING", inert(shorten(row.t))) end
  if row.k == "d" then return L("STAGE_ROW_DIRECTION", inert(shorten(row.t))) end
  local text = inert(shorten(row.t))
  if row.c == "EMOTE" then text = L("STAGE_ROW_EMOTE", text) elseif row.c == "YELL" then text = L("STAGE_ROW_YELL", text) end
  local line = L("STAGE_ROW_LINE", inert(ns.Stage.roleName(row.r)), text)
  if mine then line = L("STAGE_ROW_MINE", line) end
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
  local route = session.routes and session.routes[session.at]
  if route and #route > 1 then return session.isDirector and L.STAGE_CHOOSE or L.STAGE_WAIT_CHOICE end
  local untilMine, undecided = ns.Stage.linesUntilMine()
  if untilMine == 0 then
    -- A play's line goes only with a click on its card or the Speak key (Core/Prime.lua).
    if ns.Client.bindingText("MUMMER_SPEAK") then return L.STAGE_STATUS_YOUR_LINE_KEY end
    return L.STAGE_STATUS_YOUR_LINE
  end
  local owner = ns.Stage.ownerOf(session.at)
  local waiting = owner and L("STAGE_STATUS_WAITING_FOR", ns.Comm.shortName(owner)) or nil
  if untilMine then
    local soon = L("STAGE_STATUS_YOURS_IN", untilMine)
    return waiting and (waiting .. "  " .. soon) or soon
  end
  return waiting or (undecided and L.STAGE_PENDING_CHOICE or L.STAGE_STATUS_NO_MORE_LINES)
end

local function subText(session)
  local who = ns.StageView.whoText(session)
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
    local afterChoices = buttonRow(P.choices, pad, y, gap)
    if afterChoices > y then y = afterChoices + gap end
    local afterControls = buttonRow({ P.places, P.startPause, P.back, P.skip, P.scenes, P.cueAgain }, pad, y, gap)
    y = afterControls > y and (afterControls + gap) or afterControls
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
  if not P.offer or P.offer.id ~= offer.id then offerRole = nil end
  P.mode = "offer"
  P.offer = offer
  P.title:setText(inert(offer.name))
  local from = L("STAGE_OFFER_FROM", ns.Comm.shortName(offer.director))
  P.sub:setText(offer.private and L("STAGE_WITH_KIND", from, L.STAGE_PRIVATE_SUB) or from)
  P.offerText:setText(L("STAGE_OFFER_TEXT", offer.count, #offer.roles))
  if not (offerRole and offer.roles[offerRole]) then offerRole = nil end
  P.offerRole:setOptions(offerOptions(offer))
  P.offerRole:set(offerRole or 0)
  P.offerText.frame:Show(); P.offerRole.frame:Show(); P.join.frame:Show(); P.notNow.frame:Show()
  for _, label in ipairs(P.rows) do label.frame:Hide() end
  for _, choice in ipairs(P.choices) do choice.frame:Hide() end
  for _, b in ipairs({ P.places, P.startPause, P.back, P.skip, P.scenes, P.cueAgain, P.company, P.leave }) do b.frame:Hide() end
  P.status.frame:Hide()
end

local function paintRows(session)
  local first = session.at - BEFORE
  local player = ns.Comm.me()
  local beyondBranch = false
  for n, label in ipairs(P.rows) do
    local i = first + n - 1
    local has = not beyondBranch and session.play and session.play.rows[i] ~= nil
    label.frame:SetShown(has)
    if has then
      local mine = player and ns.Stage.ownerOf(i) == player
      label:setText(rowText(session, i, mine))
      if i >= session.at and session.routes and session.routes[i] then beyondBranch = true end
      label:setColor(i == session.at and (mine and "accent" or "ink") or "muted")
    end
  end
end

local START_TEXT = { playing = "STAGE_PAUSE", paused = "STAGE_GO_ON", ended = "STAGE_FROM_TOP" }

-- The director's buttons while the play can still change; From the top once it has ended.
local function paintControls(session)
  local directing = session.isDirector and session.state ~= "ended"
  local route = directing and session.state == "playing" and session.routes and session.routes[session.at]
  for index, choice in ipairs(P.choices) do
    local at = route and #route > 1 and route[index]
    choice.frame:SetShown(at and true or false)
    if at then
      choice:setText(inert(session.play.rows[at].t))
      UI.Tooltip.attach(choice.frame, choice.text)
    end
  end
  P.places.frame:SetShown(directing and session.state == "casting" and not session.rehearsal)
  P.startPause.frame:SetShown(session.isDirector)
  P.startPause:setText(L[START_TEXT[session.state] or "STAGE_START"])
  P.back.frame:SetShown(directing)
  P.skip.frame:SetShown(directing)
  -- A director's copy is fixed for the session, even if the saved play is edited.
  if directing and P.headingSession ~= session.id then
    P.headings, P.headingSession = ns.Play.headings(session.play), session.id
  end
  P.scenes.frame:SetShown(directing and #P.headings > 1)
  P.cueAgain.frame:SetShown(session.dropped ~= nil and session.dropped == session.at and session.state == "playing")
  P.company.frame:Show()
  P.leave.frame:Show()
  P.leave:setText(ns.StageView.leaveText(session))
end

local function paintSession(session)
  P.mode = "session"
  P.offer = nil
  P.title:setText(inert(session.name))
  P.sub:setText(subText(session))
  P.offerText.frame:Hide(); P.offerRole.frame:Hide(); P.join.frame:Hide(); P.notNow.frame:Hide()
  paintRows(session)
  P.status.frame:Show()
  P.status:setText(statusText(session))
  paintControls(session)
end

local function stopTicker()
  if ticker then ticker:Cancel(); ticker = nil end
end

local function tick()
  local session = ns.Stage.current()
  if not session or not P.frame:IsShown() then stopTicker() return end
  local before = P.status.frame:GetHeight()
  P.status:setText(statusText(session))
  if math.abs(P.status.frame:GetHeight() - before) > 0.01 then layout() end
end

local function paint()
  if not P then return end
  local session = ns.Stage.current()
  local offer = not session and ns.Stage.offers()[1] or nil
  if hidden or not (session or offer) then stopTicker(); P.frame:Hide() return end
  if session then paintSession(session) else paintOffer(offer) end
  layout()
  if not P.frame:IsShown() then place() end
  P.frame:Show()
  if session and (session.state == "places" or (session.state == "playing" and not session.play)) then
    if not ticker then ticker = ns.Client.every(1, tick) end
  else stopTicker() end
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
  local current = ns.Play.headingBefore(session.play, session.at)
  for _, heading in ipairs(P.headings) do
    local index = heading.index
    items[#items + 1] = { text = inert(heading.text), checked = current == index,
      onClick = function() ns.Stage.jump(index) end }
  end
  UI.Menu.open(P.scenes.frame, items)
end

-- Pressed and moved, the card follows the mouse; let go, it stays there.
local function makeDraggable(frame)
  frame:SetMovable(true)
  if frame.SetClampedToScreen then frame:SetClampedToScreen(true) end
  script(frame, "OnMouseDown", function(_, button)
    if button ~= "LeftButton" then return end
    P.from = { frame:GetCenter() }
    frame:StartMoving()
  end, "Prompter.drag")
  script(frame, "OnMouseUp", function(_, button)
    if button ~= "LeftButton" or not P.from then return end
    frame:StopMovingOrSizing()
    local x, y = frame:GetCenter()
    local from = P.from
    P.from = nil
    if x and from[1] and (math.abs(x - from[1]) > DRAG_MIN or math.abs(y - from[2]) > DRAG_MIN) then
      ns.Store.setStagePrompterAt(x, y)
    end
    place()
  end, "Prompter.drop")
  script(frame, "OnHide", function()
    if P.from then frame:StopMovingOrSizing() end
    P.from = nil
  end, "Prompter.hide")
end

local function joinOffer()
  local offer = P.offer
  if not offer then return end
  local wanted = offerRole and offer.roles[offerRole] or nil
  offerRole = nil
  local ok, err = ns.Stage.join(offer.id, wanted)
  if not ok then print(err); paint() end
end

local function buildOfferParts(frame)
  P.offerText = UI.Label(frame, { wrap = true })
  P.offerRole = UI.Dropdown(frame, { options = { { value = 0, text = L.STAGE_ANY_ROLE } },
    onChange = function(value) offerRole = value ~= 0 and value or nil end })
  P.join = UI.Button(frame, { kind = "primary", text = L.STAGE_JOIN, onClick = joinOffer })
  P.notNow = UI.Button(frame, { kind = "plain", text = L.STAGE_NOT_NOW, onClick = function()
    if P.offer then ns.Stage.dismissOffer(P.offer.id) end
  end })
end

local function button(frame, kind, text, tip, onClick)
  return UI.Button(frame, { kind = kind, text = text, tooltip = tip, onClick = onClick })
end

local function buildSessionParts(frame)
  P.choices = {}
  for i = 1, 4 do
    P.choices[i] = button(frame, "primary", "", nil, function() ns.Stage.choose(i) end)
  end
  for n = 1, BEFORE + 1 + AFTER do P.rows[n] = UI.Label(frame, { wrap = true }) end
  P.status = UI.Label(frame, { font = "small", color = "accent", wrap = true })
  P.places = button(frame, "plain", L.STAGE_PLACES, L.STAGE_PLACES_TIP, function() ns.Stage.places() end)
  P.startPause = button(frame, "primary", L.STAGE_START, L.STAGE_START_TIP, startPause)
  P.back = button(frame, "plain", L.STAGE_BACK, L.STAGE_BACK_TIP, function() ns.Stage.back() end)
  P.skip = button(frame, "plain", L.STAGE_SKIP, L.STAGE_SKIP_TIP, function() ns.Stage.skip() end)
  P.scenes = button(frame, "plain", L.STAGE_SCENES, L.STAGE_SCENES_TIP, scenesMenu)
  P.cueAgain = button(frame, "primary", L.STAGE_CUE_AGAIN, L.STAGE_CUE_AGAIN_TIP, function() ns.Stage.cueAgain() end)
  P.company = button(frame, "plain", L.STAGE_COMPANY_BUTTON, L.STAGE_COMPANY_TIP, function() ns.Window.open("stage", "company") end)
  P.leave = button(frame, "danger", L.STAGE_LEAVE, L.STAGE_LEAVE_TIP, function() ns.StageView.leave() end)
end

local function build()
  P = { rows = {} }
  local frame = UI.Panel(UIParent, { kind = "popup" }).frame
  P.frame = frame
  frame:SetFrameStrata("DIALOG")
  frame:Hide()
  makeDraggable(frame)
  P.title = UI.Label(frame, { font = "head", color = "accent" })
  P.sub = UI.Label(frame, { font = "small", color = "muted", wrap = true })
  P.close = UI.IconButton(frame, { glyph = L.GLYPH_CLOSE, tooltip = L.STAGE_PROMPTER_CLOSE_TIP,
    onClick = function() Prompter.hide() end })
  buildOfferParts(frame)
  buildSessionParts(frame)
  ns.Client.listen("UPDATE_BINDINGS", function()
    if frame:IsShown() and ns.Prime.endless() then tick() end
  end)
  UI.restyle(function() if P.frame:IsShown() then layout() end end)
end

-- Show the prompter (it stays hidden when there is neither a play nor an offer).
function Prompter.show()
  hidden = false
  if not P then build() end
  paint()
end

function Prompter.hide()
  hidden = true
  stopTicker()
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
