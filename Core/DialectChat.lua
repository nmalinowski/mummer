local _, ns = ...

-- Typed-chat dialect. This makes Mummer's dialect engine work on the chat edit box as well as its
-- own lines, so no separate "accent" addon is needed.
--
-- Nothing of the game's is replaced. On every client the chat box's own SendText method parses the
-- box (box:ParseText(1)), then calls box:OnPreSendText, which fires the EventRegistry event
-- "ChatFrame.OnEditBoxPreSendText" for addons to make final edits, and only then reads the text it
-- sends. That event is the send hook: it reaches every chat box, the whisper windows the game opens
-- during play included. Only where a client lacks it, a secure post-hook on the box's ParseText
-- method (and on the old global ChatEdit_ParseText, which the current clients keep only as an alias
-- the send never calls) does the same job; the remembered last text makes a second hook for the same
-- send change nothing. Slash commands and macros run through the game's own code untouched. Live
-- rewriting ("Rewrite as I type") uses HookScript on each box's OnTextChanged, put in when the box
-- first takes the focus. Every hook body is guarded, so an error in the dialect can never stop the
-- player's message from being sent. Lua 5.1 only.
local DialectChat = {}

local enabled = true

-- Out of character (/mum ooc, or the followed roleplay addon's status) typed chat keeps no accent.
local function current()
  if enabled == false or not ns.Store.ready() then return nil end
  if ns.Persona and not ns.Persona.isIC() then return nil end
  local voice = ns.Store.voice()
  if not voice then return nil end
  local name, custom = voice.dialect, voice.dialectCustom
  if not ns.Dialect.active(name, custom) then return nil end
  return name or "none", custom, voice.dialectStrength, voice.dialectChannels, voice.dialectLive == true,
    voice.dialectWords, voice.dialectSounds
end

-- Which channel groups the voice's dialect applies to in typed chat. Whispers (Battle.net ones too)
-- are off unless chosen; the other groups are on unless switched off. Numbered channels (General,
-- Trade, communities) and any chat type not listed here are never dialected.
local GROUP_OF = {
  SAY = "say", YELL = "say", EMOTE = "emote",
  PARTY = "group", PARTY_LEADER = "group", RAID = "group", RAID_LEADER = "group", RAID_WARNING = "group",
  INSTANCE_CHAT = "group", INSTANCE_CHAT_LEADER = "group",
  GUILD = "guild", OFFICER = "guild",
  WHISPER = "whisper", BN_WHISPER = "whisper",
}

local function channelOn(channels, kind)
  local group = kind and GROUP_OF[kind]
  if not group then return false end
  if group == "whisper" then return type(channels) == "table" and channels.whisper == true end
  return not (type(channels) == "table" and channels[group] == false)
end

local function acceptsExternal()
  local voice = ns.Store.ready() and ns.Store.voice()
  return voice and voice.dialectAccept == true or false
end

-- The box's chat type. The game keeps it as an attribute; the plain field is read only where a box
-- has no such attribute (an addon's own box).
local function channelKind(box)
  local kind
  if type(box.GetAttribute) == "function" then
    local ok, value = pcall(box.GetAttribute, box, "chatType")
    if ok then kind = value end
  end
  if type(kind) ~= "string" or kind == "" then kind = box.chatType end
  if type(kind) ~= "string" or kind == "" then return nil end
  return kind
end

-- A slash command, a client command (".gm on" on some servers) or a bot command ("!roll") is left
-- exactly as typed.
local function isCommand(text)
  return text:sub(1, 1) == "/" or text:find("^[%.!]%a") ~= nil
end

local translating

-- A box's text as we last left it at send time (changed or not). The send can be caught by more
-- than one hook; this stops the line being dialected (and its accent strength rolled) twice.
local lastText = setmetatable({}, { __mode = "k" })

-- The lines this box sent after we dialected them, most recent last. The game's chat history
-- recalls them as sent; sending one again must not dialect it a second time.
local PRODUCED_MAX = 64
local produced = setmetatable({}, { __mode = "k" })

local function remember(box, text)
  local list = produced[box]
  if not list then list = {}; produced[box] = list end
  list[#list + 1] = text
  if #list > PRODUCED_MAX then table.remove(list, 1) end
end

local function wasProduced(box, text)
  local list = produced[box]
  if not list then return false end
  for i = #list, 1, -1 do
    if list[i] == text then return true end
  end
  return false
end

-- Where a settled start falls inside a word (a backspace in mid-word settles all that is there), the
-- rest of that word counts as settled too: "here" typed after "w" is the end of "where", not a word.
local WORD_CHAR = "[%w'\128-\255]"

local function pastWord(text, len)
  if len <= 0 or len >= #text or not text:sub(len, len):find(WORD_CHAR) then return len end
  while len < #text and text:sub(len + 1, len + 1):find(WORD_CHAR) do len = len + 1 end
  return len
end

-- Live rewriting state per box (weak-keyed): text is the box text as last seen, len how much of
-- its start is settled (already dialected, or left as it is on purpose).
local liveState = setmetatable({}, { __mode = "k" })

local function setBoxText(box, text)
  local focused = type(box.HasFocus) == "function" and box:HasFocus() or false
  translating = true
  local ok, err = pcall(function()
    box:SetText(text)
    if focused and type(box.SetFocus) == "function" then box:SetFocus() end
    if type(box.SetCursorPosition) == "function" then box:SetCursorPosition(#text) end
  end)
  translating = false
  if not ok then error(err, 0) end
end

-- Rewrite a box's text now, as at send time. Exposed for tests and for addons that want to
-- translate a box directly. With live rewriting on, only the part typed since the last live rewrite
-- is dialected, so nothing is dialected twice.
function DialectChat.translateBox(box)
  if translating or not box or type(box.GetText) ~= "function" or type(box.SetText) ~= "function" then return end
  local name, custom, strength, channels, live, words, sounds = current()
  if not name then return end
  local text = box:GetText()
  if type(text) ~= "string" or text == "" or isCommand(text) then return end
  if lastText[box] == text then return end   -- already handled by an earlier hook for this send
  if wasProduced(box, text) then return end  -- a line recalled from the history, dialected when first sent
  local kind = channelKind(box)
  if not channelOn(channels, kind) then return end
  lastText[box] = text
  local keep = 0
  local state = liveState[box]
  if live and state and state.text == text then keep = pastWord(text, math.min(state.len, #text)) end
  local head, tail = text:sub(1, keep), text:sub(keep + 1)
  -- The tail goes on the sentence the settled head began (an emote's quote starts its own).
  local function translate(piece)
    local out = ns.Dialect.apply(piece, name, custom, strength, words, sounds, kind ~= "EMOTE" and head or nil)
    if acceptsExternal() then out = ns.Dialect.external(out) end
    return out
  end
  -- An emote is stage direction with speech inside it: only the quoted part is translated, so the
  -- action stays readable. Every other channel is speech throughout.
  local done = kind == "EMOTE" and ns.Dialect.quoted(tail, translate) or translate(tail)
  local result = done == tail and text or keep > 0 and ns.Dialect.fit(head .. done) or done
  lastText[box] = result
  if result == text then return end
  remember(box, result)
  setBoxText(box, result)
  if state then state.text, state.len = result, #result end
end

-- Live rewriting (the voice's opt-in): as the player types, each completed word (everything up to
-- the last space) is dialected in place, while the word being typed and the cursor stay put. The
-- send hook still finishes the rest of the line. State is per box, weak-keyed.
function DialectChat.translateLive(box)
  if translating or not box or type(box.GetText) ~= "function" or type(box.SetText) ~= "function" then return end
  local name, custom, strength, channels, live, words, sounds = current()
  if not name or not live then return end
  local text = box:GetText()
  if type(text) ~= "string" then return end
  -- The per-box state exists even for an empty box or a slash command: an emptied box means the
  -- next message starts over, and a command leaves nothing to continue.
  local state = liveState[box] or { len = 0, text = "" }
  liveState[box] = state
  if text == "" then
    state.len, state.text = 0, ""
    return
  end
  if isCommand(text) then
    state.len, state.text = #text, text
    return
  end
  -- A link or colour code in the box is left for the send, which shields the whole link: rewriting
  -- a piece of one here could break the code inside it. What is settled stays settled.
  if text:find("|", 1, true) then
    state.text = text
    return
  end
  local kind = channelKind(box)
  if not channelOn(channels, kind) then return end
  -- Emote narration is left alone until send, where only the quoted speech is translated: rewriting
  -- the whole box live would change the action wording as well.
  if kind == "EMOTE" then
    state.text = text
    return
  end
  if text == state.text then return end    -- our own SetText echo, or nothing new
  local cursor = type(box.GetCursorPosition) == "function" and box:GetCursorPosition() or #text
  if type(cursor) ~= "number" then cursor = #text end
  -- Only text typed on at the end is ever dialected. Anything else (backspace, a selection deleted,
  -- typing in the middle) settles what is there as it is, so deleting never fights a replacement or
  -- re-dialects text that has already been transformed.
  local grew = #text > #state.text and text:sub(1, #state.text) == state.text
  if not grew then
    state.len, state.text = #text, text
    return
  end
  state.text = text
  if cursor ~= #text then return end   -- only the tail is being typed into
  if state.len > #text then state.len = #text end
  local start = pastWord(text, state.len)
  local lastSpace = text:match("^.*()%s")
  if not lastSpace or lastSpace <= start then return end
  local segment = text:sub(start + 1, lastSpace)
  if #segment > 250 then return end   -- a pasted wall of text: leave it for the send
  local transformed = ns.Dialect.apply(segment, name, custom, strength, words, sounds, text:sub(1, start))
  local rest = text:sub(lastSpace + 1)
  if transformed == segment then
    state.len = lastSpace
    return
  end
  local newText = text:sub(1, start) .. transformed .. rest
  setBoxText(box, newText)
  state.text = newText
  state.len = start + #transformed
end

-- The box's text was set by code, not typed: a line recalled from the chat history, a link
-- inserted, the game clearing the box. Text added at the end (an inserted link) changes nothing
-- settled; anything else is a new text, settled if we produced it (a recalled line) so typing on
-- after it never dialects it again.
local function noteSet(box)
  local text = box:GetText()
  if type(text) ~= "string" then return end
  local state = liveState[box] or { len = 0, text = "" }
  liveState[box] = state
  if text == state.text then return end
  if text == "" then
    state.len, state.text = 0, ""
  elseif state.text ~= "" and #text > #state.text and text:sub(1, #state.text) == state.text then
    state.text = text
  else
    state.len = wasProduced(box, text) and #text or 0
    state.text = text
  end
end

local function onTextChanged(box, userInput)
  if translating or type(box) ~= "table" or type(box.GetText) ~= "function" then return end
  -- A changed text is a new line to send: forget what the last send left in the box.
  if lastText[box] ~= nil and box:GetText() ~= lastText[box] then lastText[box] = nil end
  if userInput == false then noteSet(box) else DialectChat.translateLive(box) end
end

local guardedText = ns.Guard.wrap(onTextChanged, "DialectChat.live")

local attached = setmetatable({}, { __mode = "k" })

local function attach(box)
  if type(box) ~= "table" or attached[box] or type(box.HookScript) ~= "function" then return end
  attached[box] = true
  box:HookScript("OnTextChanged", function(self, userInput) guardedText(self, userInput) end)
end

-- The game parses the box with send = 1 just before it reads the text to send; send = 0 is the
-- parse it runs as the player types, which we use only to meet chat boxes made after login.
local function onParse(box, send)
  if type(box) ~= "table" then return end
  attach(box)
  if send == 1 or send == true then DialectChat.translateBox(box) end
end

local guardedParse = ns.Guard.wrap(onParse, "DialectChat.send")

-- EventRegistry calls a callback registered without extra arguments as func(owner, ...).
local function onPreSend(_, box) guardedParse(box, 1) end
local onFocus = ns.Guard.wrap(function(_, box) attach(box) end, "DialectChat.focus")

-- Each hook is put in once, never again (hooksecurefunc cannot be taken back).
local parseHooked, eventsHooked = false, false
local boxMethodHooked = setmetatable({}, { __mode = "k" })

local function hookBoxMethod(box)
  if type(box) ~= "table" or boxMethodHooked[box] or type(box.ParseText) ~= "function" then return end
  if type(hooksecurefunc) ~= "function" then return end
  boxMethodHooked[box] = true
  hooksecurefunc(box, "ParseText", function(self, send) guardedParse(self, send) end)
end

-- Whether the send event is hooked; the ParseText hooks are then not needed and not put in.
local function hookEvents()
  if eventsHooked then return true end
  local registry = rawget(_G, "EventRegistry")
  if type(registry) ~= "table" or type(registry.RegisterCallback) ~= "function" then return false end
  eventsHooked = pcall(registry.RegisterCallback, registry, "ChatFrame.OnEditBoxPreSendText", onPreSend, DialectChat)
  if eventsHooked then
    pcall(registry.RegisterCallback, registry, "ChatFrame.OnEditBoxFocusGained", onFocus, DialectChat)
  end
  return eventsHooked
end

local function hookAll()
  local viaEvent = hookEvents()
  if not viaEvent and not parseHooked and type(hooksecurefunc) == "function" and type(rawget(_G, "ChatEdit_ParseText")) == "function" then
    parseHooked = true
    hooksecurefunc("ChatEdit_ParseText", function(box, send) guardedParse(box, send) end)
  end
  local count = type(NUM_CHAT_WINDOWS) == "number" and NUM_CHAT_WINDOWS or 10
  for i = 1, math.max(count, 10) do
    local box = rawget(_G, "ChatFrame" .. i .. "EditBox")
    attach(box)
    if not viaEvent then hookBoxMethod(box) end
  end
end

-- Kept for callers that want to switch the engine off by hand; translation itself reads the voice
-- each time (a cached flag went stale when it was read before the saved data had loaded).
function DialectChat.enable(value) enabled = value and true or false end

ns.Client.listen("PLAYER_LOGIN", function() hookAll() end)
ns.Client.listen("PLAYER_ENTERING_WORLD", function() hookAll() end)
ns.Client.listen("ADDON_LOADED", function(addon) if addon == "Mummer" then hookAll() end end)

ns.DialectChat = DialectChat
