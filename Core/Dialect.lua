local _, ns = ...

-- Per-voice speech dialects. Mummer sends lines straight to chat, so addons that rewrite the
-- edit box as you type do not see them. This module dialects a line after variables are resolved,
-- just before it is sent, and can also borrow a translator from a dialect addon when one is present.
-- The built-in dictionaries are ours (no addon code is copied). Lua 5.1 only.
local Dialect = {}

local MAX_TEXT = 255

-- A dialect is a name, a label key, and replacements: whole words first, then phrases, then common
-- letter patterns. Keys are lowercase; values keep their own casing for capitalised input.
-- Patterns are plain substrings, never Lua patterns, and are applied longest first where it matters.
local DIALECTS = {
  none = { key = "DIALECT_NONE", words = {}, patterns = {} },
  troll = { key = "DIALECT_troll",
    words = {
      ["you"] = "ya", ["your"] = "ya", ["yours"] = "ya's", ["friend"] = "bruddah", ["friends"] = "bruddahs",
      ["man"] = "mon", ["woman"] = "sistah", ["girl"] = "lil' one", ["boy"] = "lil' one",
      ["hello"] = "howzit", ["hi"] = "howzit", ["goodbye"] = "later, mon", ["yes"] = "yeah, mon",
      ["no"] = "nuttin' doing", ["is"] = "be", ["are"] = "be", ["am"] = "be", ["was"] = "be done",
      ["the"] = "da", ["that"] = "dat", ["this"] = "dis", ["these"] = "dese", ["those"] = "dose",
      ["them"] = "dem", ["there"] = "dere", ["with"] = "wit'", ["my"] = "me", ["not"] = "ain't",
      ["walked"] = "walkin'", ["was"] = "be done",
      ["money"] = "coin", ["kill"] = "send", ["dead"] = "gone to Bwonsamdi", ["death"] = "da crossing",
      ["please"] = "do me a solid", ["thank"] = "t'anks", ["thanks"] = "t'anks", ["sorry"] = "my bad, mon",
      ["angry"] = "hot", ["afraid"] = "skittish", ["hurry"] = "hustle", ["slow"] = "take it easy",
      ["strong"] = "tough", ["smart"] = "clever one", ["fool"] = "t'ing what got no sense",
      ["fight"] = "scrap", ["fighting"] = "scrappin'", ["run"] = "hustle", ["walking"] = "walkin'",
    },
    patterns = {
      ["ing "] = "in' ", ["ing"] = "in'", ["and"] = "an'", ["ever"] = "eva", ["over"] = "ova",
      ["never"] = "neva", ["brother"] = "bruddah", ["sister"] = "sistah", ["where"] = "whe'",
    },
  },
  dwarf = { key = "DIALECT_dwarf",
    words = {
      ["hello"] = "hoi", ["hi"] = "hoi", ["friend"] = "lad", ["friends"] = "lads", ["man"] = "lad",
      ["boy"] = "lass", ["girl"] = "lass", ["yes"] = "aye", ["no"] = "nah", ["really"] = "verily",
      ["very"] = "verily", ["please"] = "if ye please", ["thanks"] = "much obliged", ["thank"] = "obliged",
      ["money"] = "coin", ["work"] = "craft", ["strong"] = "stout", ["angry"] = "fit to be tied",
      ["hello there"] = "hoi, lad", ["my"] = "me", ["your"] = "yer", ["you"] = "ye", ["yours"] = "yers",
      ["is"] = "is", ["are"] = "are", ["the"] = "th'", ["of"] = "o'", ["with"] = "wi'",
    },
    patterns = { ["by my beard"] = "by me beard", ["and"] = "an'", ["ever"] = "iver", ["iron"] = "iron" },
  },
  orc = { key = "DIALECT_orc",
    words = {
      ["hello"] = "lok'tar", ["hi"] = "lok'tar", ["friend"] = "brother", ["friends"] = "brothers",
      ["yes"] = "yes", ["no"] = "no", ["thank"] = "thank", ["thanks"] = "thanks", ["please"] = "please",
      ["fight"] = "battle", ["fighting"] = "battling", ["kill"] = "slay", ["enemy"] = "foe",
      ["strong"] = "strong", ["honor"] = "honor", ["victory"] = "victory", ["peace"] = "peace",
      ["my"] = "me", ["your"] = "yer", ["you"] = "ya", ["is"] = "is", ["the"] = "da",
    },
    patterns = { ["and"] = "an'", ["ing "] = "in' " },
  },
  forsaken = { key = "DIALECT_forsaken",
    words = {
      ["hello"] = "well met", ["hi"] = "well met", ["friend"] = "mortal", ["friends"] = "mortals",
      ["yes"] = "indeed", ["no"] = "hardly", ["thank"] = "I am obliged", ["thanks"] = "my thanks",
      ["death"] = "the grave", ["dead"] = "departed", ["kill"] = "reap", ["alive"] = "still breathing",
      ["my"] = "me", ["your"] = "thy", ["you"] = "thou", ["the"] = "th'", ["is"] = "is",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er", ["over"] = "o'er" },
  },
  gnome = { key = "DIALECT_gnome",
    words = {
      ["hello"] = "howdy", ["hi"] = "howdy", ["friend"] = "pal", ["friends"] = "pals",
      ["yes"] = "sure thing", ["no"] = "nope", ["big"] = "gigantic", ["small"] = "compact",
      ["machine"] = "contraption", ["gadget"] = "widget", ["smart"] = "brilliant",
      ["my"] = "me", ["your"] = "yer", ["you"] = "ya", ["is"] = "is",
    },
    patterns = { ["and"] = "an'", ["ing "] = "in' " },
  },
  elf = { key = "DIALECT_elf",
    words = {
      ["hello"] = "well met", ["hi"] = "well met", ["friend"] = "friend", ["friends"] = "friends",
      ["yes"] = "verily", ["no"] = "nay", ["please"] = "if you would", ["thanks"] = "my gratitude",
      ["fight"] = "battle", ["death"] = "the beyond", ["my"] = "me", ["your"] = "thy", ["you"] = "thou",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
  },
  goblin = { key = "DIALECT_goblin",
    words = {
      ["hello"] = "hey, buddy", ["hi"] = "hey, buddy", ["friend"] = "buddy", ["friends"] = "buddies",
      ["yes"] = "yep", ["no"] = "nope", ["money"] = "gold", ["deal"] = "deal", ["business"] = "business",
      ["buy"] = "pick up", ["sell"] = "move", ["expensive"] = "high-priced", ["cheap"] = "a steal",
      ["my"] = "me", ["your"] = "yer", ["you"] = "ya", ["is"] = "is",
    },
    patterns = { ["and"] = "an'", ["ing "] = "in' " },
  },
  pirate = { key = "DIALECT_pirate",
    words = {
      ["hello"] = "ahoy", ["hi"] = "ahoy", ["friend"] = "matey", ["friends"] = "mateys",
      ["yes"] = "aye", ["no"] = "nay", ["money"] = "doubloons", ["ship"] = "ship", ["captain"] = "cap'n",
      ["drink"] = "grog", ["kill"] = "send to Davy Jones", ["death"] = "the deep",
      ["my"] = "me", ["your"] = "yer", ["you"] = "ye", ["is"] = "be", ["the"] = "th'",
    },
    patterns = { ["over"] = "o'er", ["around"] = "a'round" },
  },
}

-- A short custom dictionary the player can write, of the form "word=replacement" separated by
-- commas or newlines. Kept as a list of lowercase plain word -> replacement pairs.
local function customPairs(text)
  local pairsTable = {}
  if type(text) ~= "string" then return pairsTable end
  for part in (text .. "\n"):gmatch("(.-)[\n,]") do
    local word, replacement = part:match("^%s*(.-)%s*=%s*(.-)%s*$")
    if word and word ~= "" and replacement ~= "" then
      pairsTable[#pairsTable + 1] = { word:lower(), replacement }
    end
  end
  table.sort(pairsTable, function(a, b) return #a[1] > #b[1] end)
  return pairsTable
end

-- For words, a letter, digit or apostrophe on either side means a part of another word. For plain
-- substrings (the "patterns") any neighbouring letter counts, but punctuation and spaces do not.
local function wordBoundary(text, a, b)
  local before = a > 1 and text:sub(a - 1, a - 1):lower()
  local after = b < #text and text:sub(b + 1, b + 1):lower()
  return not (before and before:match("[%w']")) and not (after and after:match("[%w']"))
end

local function patternBoundary(text, a, b)
  local before = a > 1 and text:sub(a - 1, a - 1):lower()
  local after = b < #text and text:sub(b + 1, b + 1):lower()
  return not (before and before:match("%w")) and not (after and after:match("%w"))
end

-- Capitalise the replacement when the source word was capitalised.
local function likeCase(source, replacement)
  local first = source:sub(1, 1)
  if first:lower() ~= first then return replacement:sub(1, 1):upper() .. replacement:sub(2) end
  return replacement
end

-- Replace whole words longest-first, then patterns longest-first, on a lowercase copy of text.
-- Both text and pattern are cut to the same lowercase form so case never matters.
local function apply(text, words, patterns)
  local lower = text:lower()
  for _, entry in ipairs(words) do
    local word, replacement = entry[1], entry[2]
    local pos = 1
    while true do
      local a, b = lower:find(word, pos, true)
      if not a then break end
      if wordBoundary(lower, a, b) then
        local original = text:sub(a, b)
        local value = likeCase(original, replacement)
        text = text:sub(1, a - 1) .. value .. text:sub(b + 1)
        lower = text:lower()
        pos = a + #value
      else
        pos = b + 1
      end
    end
  end
  for _, entry in ipairs(patterns) do
    local from, to = entry[1], entry[2]
    local pos = 1
    while true do
      local a, b = lower:find(from, pos, true)
      if not a then break end
      if patternBoundary(lower, a, b) then
        local original = text:sub(a, b)
        local value = likeCase(original, to)
        text = text:sub(1, a - 1) .. value .. text:sub(b + 1)
        lower = text:lower()
        pos = a + #value
      else
        pos = b + 1
      end
    end
  end
  return text
end

local function dictionary(name)
  return name and DIALECTS[name] or DIALECTS.none
end

function Dialect.list()
  local order = { "none", "troll", "dwarf", "orc", "forsaken", "gnome", "elf", "goblin", "pirate" }
  local out = {}
  for i, name in ipairs(order) do
    out[i] = { name = name, label = ns.L(DIALECTS[name].key) }
  end
  return out
end

function Dialect.known(name) return DIALECTS[name] ~= nil end

-- The words and patterns of a dialect, plus any custom pairs sorted longest first.
local cacheName, cacheCustom, cacheWords, cachePatterns

local function entries(name, custom)
  if name == cacheName and custom == cacheCustom and cacheWords then return cacheWords, cachePatterns end
  local def = dictionary(name)
  local words, patterns = {}, {}
  for word, replacement in pairs(def.words) do words[#words + 1] = { word, replacement } end
  for from, to in pairs(def.patterns) do patterns[#patterns + 1] = { from, to } end
  table.sort(words, function(a, b) return #a[1] > #b[1] end)
  table.sort(patterns, function(a, b) return #a[1] > #b[1] end)
  for _, pair in ipairs(customPairs(custom)) do words[#words + 1] = pair end
  cacheName, cacheCustom, cacheWords, cachePatterns = name, custom, words, patterns
  return words, patterns
end

-- Apply the voice's dialect to a resolved line. Only the spoken text is changed: emote tokens and
-- variables are resolved before this runs, and the result is cut to a chat line again.
function Dialect.apply(text, name, custom)
  if type(text) ~= "string" or text == "" then return text end
  if not DIALECTS[name] or name == "none" then
    if type(custom) ~= "string" or custom:gsub("%s", "") == "" then return text end
  end
  local words, patterns = entries(name or "none", custom)
  local result = apply(text, words, patterns)
  return ns.Schema.cut(result, MAX_TEXT)
end

-- Let a dialect addon translate the line when it publishes a usable translator. Different addons
-- expose different names; all are called with the text and must answer with a string. Mummer's own
-- dictionary still runs first, so a voice has its accent even with no such addon installed.
local HOOKS = {
  { table = "RPLingo", field = "Translate" },
  { table = "DialectChat", field = "Translate" },
  { table = "AccentChat", field = "Translate" },
  { table = "RPLingoAPI", field = "translate" },
  { table = "DialectsForever", field = "Translate" },
}

function Dialect.external(text)
  if type(text) ~= "string" or text == "" then return text end
  for _, hook in ipairs(HOOKS) do
    local root = rawget(_G, hook.table)
    local fn = type(root) == "table" and rawget(root, hook.field)
    if type(fn) == "function" then
      local ok, result = pcall(fn, text)
      if ok and type(result) == "string" and result ~= "" then return ns.Schema.cut(result, MAX_TEXT) end
    end
  end
  return text
end

ns.Dialect = Dialect
