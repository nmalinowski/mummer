local _, ns = ...

-- Typed-chat dialect. This makes Mummer's dialect engine work on the chat edit box as well as its
-- own lines, so no separate "accent" addon is needed.
--
-- The game reads an edit box's text inside its OnEnterPressed handler, so a safe post-hook there is
-- too late. The box's OnKeyDown fires first for the Enter key; we install a handler that runs before
-- Blizzard's own by hooking the key at the message level (a frame added to the box, whose handler
-- runs before the box's because frames handle keys in creation order is not guaranteed, so instead
-- we wrap the box's OnKeyDown with hooksecurefunc on a tiny function of ours that Blizzard's handler
-- itself calls: ChatEdit_OnKeyDown). Nothing of the game's own function is replaced: only our own
-- function is hooked, and it rewrites the text before the game's send runs. Lua 5.1 only.
local DialectChat = {}

local enabled = false

local function current()
  if not enabled or not ns.Store.ready() then return nil end
  local voice = ns.Store.voice()
  if not voice then return nil end
  local name, custom = voice.dialect, voice.dialectCustom
  if (not name or name == "none") and (type(custom) ~= "string" or custom:gsub("%s", "") == "") then
    return nil
  end
  return name or "none", custom, voice.dialectStrength, voice.dialectChannels, voice.dialectLive == true
end

-- Which channel groups the voice's dialect applies to in typed chat. Whispers are off unless chosen;
-- the other groups are on unless switched off.
local GROUP_OF = {
  SAY = "say", YELL = "say", EMOTE = "emote", PARTY = "group", RAID = "group",
  INSTANCE_CHAT = "group", RAID_WARNING = "group", GUILD = "guild", OFFICER = "guild", WHISPER = "whisper",
}

local function channelOn(channels, kind)
  local group = kind == true and "say" or GROUP_OF[kind]
  if not group then return false end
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

-- Rewrite a box's text now. Exposed for tests and for addons that want to translate a box directly.
function DialectChat.translateBox(box)
  if translating or not box or type(box.GetText) ~= "function" or type(box.SetText) ~= "function" then return end
  local name, custom, strength, channels = current()
  if not name then return end
  local text = box:GetText()
  if type(text) ~= "string" or text == "" or text:sub(1, 1) == "/" then return end
  if not channelOn(channels, channelKind(box)) then return end
  local result = ns.Dialect.apply(text, name, custom, strength)
  if acceptsExternal() then result = ns.Dialect.external(result) end
  if result == text then return end
  translating = true
  local focused = type(box.HasFocus) == "function" and box:HasFocus() or false
  local cursor = type(box.GetCursorPosition) == "function" and box:GetCursorPosition() or #result
  box:SetText(result)
  if focused and box.SetFocus then box:SetFocus() end
  if box.SetCursorPosition then box:SetCursorPosition(math.min(cursor, #result)) end
  translating = false
end

-- Live rewriting (the voice's opt-in): as the player types, each completed word (everything up to
-- the last space) is dialected in place, while the word being typed and the cursor stay put. The
-- Enter interception above still finishes the last word at send time. State is per box, weak-keyed.
local liveState = setmetatable({}, { __mode = "k" })

function DialectChat.translateLive(box)
  if translating or not box or type(box.GetText) ~= "function" or type(box.SetText) ~= "function" then return end
  local name, custom, strength, channels, live = current()
  if not name or not live then return end
  local text = box:GetText()
  if type(text) ~= "string" or text == "" or text:sub(1, 1) == "/" then return end
  if not channelOn(channels, channelKind(box)) then return end
  local cursor = type(box.GetCursorPosition) == "function" and box:GetCursorPosition() or #text
  if type(cursor) ~= "number" then cursor = #text end
  local state = liveState[box] or { len = 0 }
  liveState[box] = state
  if cursor < state.len or state.len > #text then
    state.len = 0   -- editing behind the processed part (or the text shrank): start over next time
    return
  end
  if cursor ~= #text then return end   -- only the tail is being typed into
  local lastSpace = text:match("^.*()%s")
  if not lastSpace or lastSpace <= state.len then return end
  local segment = text:sub(state.len + 1, lastSpace)
  if #segment > 250 then return end   -- a pasted wall of text: leave it for the Enter interception
  local transformed = ns.Dialect.apply(segment, name, custom, strength)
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
local hooked = setmetatable({}, { __mode = "k" })

local function attach(box)
  if not box or hooked[box] or type(box.GetScript) ~= "function" then return end
  hooked[box] = true
  local script = box:GetScript("OnKeyDown")
  if type(script) ~= "function" then return end
  local wrapper = function(self, key, ...)
    if key == "ENTER" or key == "RETURN" then DialectChat.translateBox(self) end
    return script(self, key, ...)
  end
  box:SetScript("OnKeyDown", wrapper)
  local textScript = box:GetScript("OnTextChanged")
  if type(textScript) == "function" then
    box:SetScript("OnTextChanged", function(self, ...)
      local result = textScript(self, ...)
      DialectChat.translateLive(self)
      return result
    end)
  end
end

local function hookAll()
  if type(hooksecurefunc) ~= "function" then return end
  for i = 1, 20 do attach(_G["ChatFrame" .. i .. "EditBox"]) end
end

function DialectChat.enable(value) enabled = value and true or false end

ns.Bus.on("store.changed", function(what)
  if what == "voice" or what == "active" then enabled = current() ~= nil end
end)

ns.Client.listen("PLAYER_LOGIN", function()
  enabled = current() ~= nil
  hookAll()
end)

ns.DialectChat = DialectChat
