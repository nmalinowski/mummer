local _, ns = ...

-- The player's emote book: each emote's mood, favourites (kept on the account) and the emotes picked
-- most recently. Read by the emote browser and the random emote key. Lua 5.1 only.
local EmoteBook = {}

local MAX_FAVOURITES, MAX_RECENT = 40, 8

local function moods() return ns.Data and ns.Data.EmoteMoods or { order = {}, tokens = {}, playful = {} } end

local function settings() return ns.Store.ready() and ns.Store.settings() or nil end

-- The mood of an emote token ("happy"), or nil for one with none.
function EmoteBook.mood(token) return type(token) == "string" and moods().tokens[token] or nil end

function EmoteBook.moodLabel(mood) return mood and ns.L("EMOTE_MOOD_" .. mood) or nil end

-- The moods in the order they are listed.
function EmoteBook.moods() return moods().order end

-- The favourite tokens, in the order they were added.
function EmoteBook.favourites()
  local saved = settings()
  return saved and saved.emoteFavourites or {}
end

function EmoteBook.isFavourite(token)
  for _, favourite in ipairs(EmoteBook.favourites()) do if favourite == token then return true end end
  return false
end

-- Add the token to the favourites, or take it off. Returns whether it is a favourite now.
function EmoteBook.toggleFavourite(token)
  local saved = settings()
  if not saved or type(token) ~= "string" or token == "" then return false end
  local list = saved.emoteFavourites
  for i, favourite in ipairs(list) do
    if favourite == token then table.remove(list, i); return false end
  end
  if #list >= MAX_FAVOURITES then return false end
  list[#list + 1] = token
  return true
end

-- The tokens picked most recently, newest first.
function EmoteBook.recent()
  local saved = settings()
  return saved and saved.emoteRecent or {}
end

-- Note that the token was picked: it moves to the front of the recent list.
function EmoteBook.used(token)
  local saved = settings()
  if not saved or type(token) ~= "string" or token == "" then return end
  local list = saved.emoteRecent
  for i = #list, 1, -1 do if list[i] == token then table.remove(list, i) end end
  table.insert(list, 1, token)
  while #list > MAX_RECENT do list[#list] = nil end
end

-- A token for the random emote key: one of the favourites the client knows, or else a friendly,
-- happy or silly one. nil when the client knows none of them.
function EmoteBook.randomToken()
  local known = {}
  for _, emote in ipairs(ns.Data.emotes()) do known[emote.token] = true end
  local pool = {}
  for _, favourite in ipairs(EmoteBook.favourites()) do
    if known[favourite] then pool[#pool + 1] = favourite end
  end
  if #pool == 0 then
    local playful = moods().playful
    for _, emote in ipairs(ns.Data.emotes()) do
      local mood = EmoteBook.mood(emote.token)
      if mood and playful[mood] then pool[#pool + 1] = emote.token end
    end
  end
  if #pool == 0 then return nil end
  return pool[ns.random(#pool)]
end

ns.EmoteBook = EmoteBook
