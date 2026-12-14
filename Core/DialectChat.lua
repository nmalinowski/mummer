local _, ns = ...

-- Typed-chat dialect. This makes Mummer's dialect engine work on the chat edit box as well as its
-- own lines, so no separate "accent" addon is needed.
--
-- Three layers, so one of them always catches the send: the game's ChatEdit_SendText is wrapped
-- (the path every chat box goes through), each box's OnEnterPressed script is wrapped (the client
-- may read the box there), and each box's OnKeyDown is wrapped for Enter (for boxes that send on the
-- key press). All run while the text is still in the box, and the translated text is remembered so a
-- second layer firing for the same message changes nothing. Nothing of the game's own function is
-- removed: only our wrappers are added, and they call the original. Lua 5.1 only.
local DialectChat = {}

local enabled = true

local function current()
  if enabled == false or not ns.Store.ready() then return nil end
  local voice = ns.Store.voice()
  if not voice then return nil end
  local name, custom = voice.dialect, voice.dialectCustom
  local hasRules = (type(voice.dialectWords) == "table" and #voice.dialectWords > 0)
    or (type(voice.dialectSounds) == "table" and #voice.dialectSounds > 0)
  if (not name or name == "none") and (type(custom) ~= "string" or custom:gsub("%s", "") == "") and not hasRules then
    return nil
  end
  return name or "none", custom, voice.dialectStrength, voice.dialectChannels, voice.dialectLive == true,
    voice.dialectWords, voice.dialectSounds
end

-- Which channel groups the voice's dialect applies to in typed chat. Whispers are off unless chosen;
-- the other groups are on unless switched off.
local GROUP_OF = {
  SAY = "say", YELL = "say", EMOTE = "emote", PARTY = "group", RAID = "group",
  INSTANCE_CHAT = "group", RAID_WARNING = "group", GUILD = "guild", OFFICER = "guild", WHISPER = "whisper",
}

local function channelOn(channels, kind)
  -- The default box is say, and it often has no chatType set at all, so an unknown kind is say
  -- (before this, typing in the ordinary say box was refused and nothing was translated).
  local group = kind == true and "say" or GROUP_OF[kind]
  if not group then group = "say" end
  if group == "whisper" then return type(channels) == "table" and channels.whisper == true end
  return not (type(channels) == "table" and channels[group] == false)
end

local function acceptsExternal()
  local voice = ns.Store.ready() and ns.Store.voice()
  return voice and voice.dialectAccept == true or false
end

local function channelKind(box)
  local kind = box and box.chatType
  if type(kind) == "string" and kind ~= "" then return kind end
  if box and type(box.channel) == "number" then
    local get = type(C_ChatInfo) == "table" and rawget(C_ChatInfo, "GetChannelInfo")
    if type(get) == "function" then
      local ok, name = pcall(get, box.channel)
      if ok and type(name) == "string" and (name:lower():find("trade") or name:lower():find("general")) then
        return true
      end
    end
  end
  return nil
end

local translating

-- A box's text as we last left it. Two hooks can fire for one message (the key press and the game's
-- send call); this stops the line being dialected twice, which could cascade replacements.
local lastText = setmetatable({}, { __mode = "k" })

-- Rewrite a box's text now. Exposed for tests and for addons that want to translate a box directly.
function DialectChat.translateBox(box)
  if translating or not box or type(box.GetText) ~= "function" or type(box.SetText) ~= "function" then return end
  local name, custom, strength, channels, _, words, sounds = current()
  if not name then return end
  local text = box:GetText()
  if type(text) ~= "string" or text == "" or text:sub(1, 1) == "/" then return end
  if lastText[box] == text then return end   -- already translated on an earlier hook
  local kind = channelKind(box)
  if not channelOn(channels, kind) then return end
  local function translate(piece)
    local out = ns.Dialect.apply(piece, name, custom, strength, words, sounds)
    if acceptsExternal() then out = ns.Dialect.external(out) end
    return out
  end
  -- An emote is stage direction with speech inside it: only the quoted part is translated, so the
  -- action stays readable. Every other channel is speech throughout.
  local result = kind == "EMOTE" and ns.Dialect.quoted(text, translate) or translate(text)
  if result == text then return end
  translating = true
  local focused = type(box.HasFocus) == "function" and box:HasFocus() or false
  local cursor = type(box.GetCursorPosition) == "function" and box:GetCursorPosition() or #result
  box:SetText(result)
  if focused and box.SetFocus then box:SetFocus() end
  if box.SetCursorPosition then box:SetCursorPosition(math.min(cursor, #result)) end
  translating = false
  lastText[box] = result
end

-- Live rewriting (the voice's opt-in): as the player types, each completed word (everything up to
-- the last space) is dialected in place, while the word being typed and the cursor stay put. The
-- Enter interception above still finishes the last word at send time. State is per box, weak-keyed.
local liveState = setmetatable({}, { __mode = "k" })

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
  if text:sub(1, 1) == "/" then
    state.len, state.text = #text, text
    return
  end
  -- A link or colour code in the box is left for the send-time translation, which shields the whole
  -- link: rewriting a piece of one here could break the code inside it.
  if text:find("|", 1, true) then
    state.len, state.text = #text, text
    return
  end
  local kind = channelKind(box)
  if not channelOn(channels, kind) then return end
  -- Emote narration is left alone until send, where only the quoted speech is translated: rewriting
  -- the whole box live would change the action wording as well.
  if kind == "EMOTE" then
    state.len, state.text = #text, text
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
  local lastSpace = text:match("^.*()%s")
  if not lastSpace or lastSpace <= state.len then return end
  local segment = text:sub(state.len + 1, lastSpace)
  if #segment > 250 then return end   -- a pasted wall of text: leave it for the Enter interception
  local transformed = ns.Dialect.apply(segment, name, custom, strength, words, sounds)
  local rest = text:sub(lastSpace + 1)
  if transformed == segment then
    state.len = lastSpace
    return
  end
  translating = true
  local focused = type(box.HasFocus) == "function" and box:HasFocus() or false
  local newText = text:sub(1, state.len) .. transformed .. rest
  box:SetText(newText)
  if focused and type(box.SetFocus) == "function" then box:SetFocus() end
  if type(box.SetCursorPosition) == "function" then box:SetCursorPosition(#newText) end
  state.text = newText
  state.len = state.len + #transformed
  translating = false
end

-- The edit box calls ChatEdit_OnEditFocusLost after it has sent. That is too late, so hook the
-- box's OnKeyDown at the point where the game itself installs it: ChatEdit_CreateEditBox (via a
-- post-hook), wrapping each box's script with our translator *before* Blizzard's handler by using a
-- separate frame with a higher frame level is not reliable; instead, hooksecurefunc on the global
-- ChatEdit_SendText cannot rewrite its argument safely, so we hook the OnKeyDown script directly.
-- Wrapping a script is safe in practice (we do not replace or remove game state) and is how the
-- accent addons themselves hook outgoing chat. Our wrapper calls Blizzard's script unchanged first
-- for every key, and translates only on Enter, when the text is still in the box.
local hinted = setmetatable({}, { __mode = "k" })

local function attach(box)
  if not box or hinted[box] or type(box.GetScript) ~= "function" then return end
  local wrapped = false
  local script = box:GetScript("OnKeyDown")
  if type(script) == "function" then
    box:SetScript("OnKeyDown", function(self, key, ...)
      if key == "ENTER" or key == "RETURN" then DialectChat.translateBox(self) end
      return script(self, key, ...)
    end)
    wrapped = true
  end
  local textScript = box:GetScript("OnTextChanged")
  if type(textScript) == "function" then
    box:SetScript("OnTextChanged", function(self, ...)
      lastText[self] = nil   -- the player is editing: this text has not been dialected
      local result = textScript(self, ...)
      DialectChat.translateLive(self)
      return result
    end)
    wrapped = true
  end
  -- Clients that read the box in its OnEnterPressed script are covered here too, and this runs
  -- before the game's handler because ours calls it, not the other way round.
  local enterScript = box:GetScript("OnEnterPressed")
  if type(enterScript) == "function" then
    box:SetScript("OnEnterPressed", function(self, ...)
      DialectChat.translateBox(self)
      return enterScript(self, ...)
    end)
    wrapped = true
  end
  if wrapped then hinted[box] = true end
end

-- The game's own send function, wrapped so the text is still in the box when it is dialected. This
-- is the path every chat box goes through, including boxes created after login and boxes whose key
-- handling is not a Lua script. translateBox refuses to transform a text it already transformed, so
-- having both this and the key hook never dialects a line twice.
local sendWrapper

local function hookSend()
  if type(ChatEdit_SendText) ~= "function" or ChatEdit_SendText == sendWrapper then return end
  local original = ChatEdit_SendText
  sendWrapper = function(box, ...)
    if box then DialectChat.translateBox(box) end
    return original(box, ...)
  end
  ChatEdit_SendText = sendWrapper
end

-- Wrapping ChatEdit_OnEnterPressed where the client has it covers the older send path too; the
-- translated-text guard makes all of these safe to stack.
local enterWrapper

local function hookEnter()
  if type(ChatEdit_OnEnterPressed) ~= "function" or ChatEdit_OnEnterPressed == enterWrapper then return end
  local original = ChatEdit_OnEnterPressed
  enterWrapper = function(box, ...)
    if box then DialectChat.translateBox(box) end
    return original(box, ...)
  end
  ChatEdit_OnEnterPressed = enterWrapper
end

local createHooked

local function hookAll()
  hookSend()
  hookEnter()
  for i = 1, 20 do attach(_G["ChatFrame" .. i .. "EditBox"]) end
  if not createHooked and type(hooksecurefunc) == "function" and type(ChatEdit_CreateEditBox) == "function" then
    createHooked = true
    hooksecurefunc("ChatEdit_CreateEditBox", function() hookAll() end)
  end
end

-- Kept for callers that want to switch the engine off by hand; translation itself reads the voice
-- each time (a cached flag went stale when it was read before the saved data had loaded).
function DialectChat.enable(value) enabled = value and true or false end

ns.Bus.on("store.changed", function(what)
  if what == "voice" or what == "active" then hookAll() end
end)

ns.Client.listen("PLAYER_LOGIN", function() hookAll() end)
ns.Client.listen("PLAYER_ENTERING_WORLD", function() hookAll() end)
ns.Client.listen("ADDON_LOADED", function(addon) if addon == "Mummer" then hookAll() end end)

ns.DialectChat = DialectChat
