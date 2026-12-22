local _, ns = ...

-- The conversational replies detector: listens to public chat and hands each message to
-- Core/Replies.lua, which matches it against the voice's reply rules and fires a response.
-- Lua 5.1 only.
local Client = ns.Client

local HEARD_EVENTS = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_EMOTE", "CHAT_MSG_TEXT_EMOTE" }
local started = false

local function start()
  if started then return end
  started = true
  for _, event in ipairs(HEARD_EVENTS) do
    Client.listen(event, function(text, sender)
      if not ns.Replies.wanted() then return end
      local message = Client.readString(text)
      local from = Client.readString(sender)
      if not message or not from then return end
      ns.Replies.hear(message, from)
    end)
  end
  Client.listen("PLAYER_ENTERING_WORLD", function() ns.Replies.reset() end)
end

ns.Bus.on("store.loaded", start)
if ns.Store.ready() then start() end
