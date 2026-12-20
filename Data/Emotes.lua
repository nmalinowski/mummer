local _, ns = ...

-- The emotes this client knows, read from its own globals: EMOTE<n>_TOKEN is the token DoEmote takes
-- and EMOTE<n>_CMD1 the slash command a player types. Built on first use and kept. Lua 5.1 only.
ns.Data = ns.Data or {}

-- Clients number their emotes well below this, with gaps, so every index up to it is read.
local MAX_INDEX = 700

local cache

-- { { token = "WAVE", label = "wave" }, ... } sorted by label, each token once. The label is the
-- first slash command without its slash (the player's own language), or the token in lower case
-- where the client has no command for it. An empty list on a client with none.
function ns.Data.emotes()
  if cache then return cache end
  local emotes, seen = {}, {}
  for index = 1, MAX_INDEX do
    local token = _G["EMOTE" .. index .. "_TOKEN"]
    if type(token) == "string" and token ~= "" and not seen[token] then
      seen[token] = true
      local command = _G["EMOTE" .. index .. "_CMD1"]
      local label = type(command) == "string" and (command:gsub("^%s*/", "")) or ""
      if label == "" then label = token:lower() end
      emotes[#emotes + 1] = { token = token, label = label }
    end
  end
  table.sort(emotes, function(a, b)
    local labelA, labelB = a.label:lower(), b.label:lower()
    if labelA ~= labelB then return labelA < labelB end
    return a.token < b.token
  end)
  cache = emotes
  return emotes
end
