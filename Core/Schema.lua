local _, ns = ...

-- Saved-data shape, defaults and repair. Pure data: no game APIs. Lua 5.1 only.
local Schema = {}

local MAX_TEXT = 255
local MAX_COOLDOWN = 3600
local WHEEL_SLOTS = 8
local WHEEL_PAGES = 10
local MAX_PAGE_NAME = 24  -- bytes in a wheel page's name
Schema.MAX_PAGE_NAME = MAX_PAGE_NAME
Schema.SCENE_KEYS = 10
-- How long a line waits outdoors for a key press or a click (settings.primeExpiry), in seconds.
local PRIME_EXPIRY, PRIME_EXPIRY_MAX = 20, 120
Schema.PRIME_EXPIRY, Schema.PRIME_EXPIRY_MAX = PRIME_EXPIRY, PRIME_EXPIRY_MAX
local CHANNELS = { SAY = true, YELL = true, EMOTE = true, PARTY = true, RAID = true, INSTANCE = true, AUTO = true, PET = true }
local PACINGS = { quiet = true, moderate = true, chatty = true, custom = true }
local PREMADES = { starter = true, class = true, race = true, personality = true }
local MAX_NAME = 64       -- bytes in a scene name
Schema.MAX_NAME = MAX_NAME
local MAX_WORD = 32       -- bytes in the voice's fallback target and neutral honorific
Schema.MAX_WORD = MAX_WORD

-- Words the slash command handles itself: no scene name may begin with one, or /mum <name>
-- would run the command instead of playing the scene.
local RESERVED = {
  mute = true, ooc = true, ic = true, voice = true, log = true, test = true,
  export = true, import = true, pace = true, link = true, classes = true, gallery = true, theme = true,
  debug = true, starters = true, personality = true, lore = true, random = true, quirk = true, last = true,
  journal = true, setup = true, news = true,
  favors = true, favours = true, ask = true,
}

-- Note kinds in the order they are reported; each maps to a locale key taking a count.
local NOTE_ORDER = { "reset", "type", "channel", "range", "cut", "ids", "names", "wheel", "chars", "dropped" }
local NOTE_KEYS = {
  reset = "SCHEMA_RESET", type = "SCHEMA_TYPE", channel = "SCHEMA_CHANNEL", range = "SCHEMA_RANGE",
  cut = "SCHEMA_CUT", ids = "SCHEMA_IDS", names = "SCHEMA_NAMES", wheel = "SCHEMA_WHEEL",
  chars = "SCHEMA_CHARS", dropped = "SCHEMA_DROPPED",
}

-- Trim whitespace in linear time: gsub("%s+$") backtracks quadratically on a long run of spaces.
function Schema.trim(s)
  s = tostring(s or "")
  local first = s:find("%S")
  if not first then return "" end
  return s:sub(first, s:match("^.*()%S") or #s)
end

-- Cut text to at most maxBytes without splitting a multi-byte UTF-8 character.
function Schema.cut(text, maxBytes)
  if type(text) ~= "string" then return "" end
  if type(maxBytes) ~= "number" or maxBytes ~= maxBytes then return text end
  maxBytes = math.floor(maxBytes)
  if maxBytes <= 0 then return "" end
  if #text <= maxBytes then return text end
  local i = maxBytes
  -- The byte after the cut must start a character, not continue one.
  while i > 0 do
    local b = string.byte(text, i + 1)
    if b < 128 or b >= 192 then break end
    i = i - 1
  end
  return string.sub(text, 1, i)
end

-- Removes WoW's escape sequences (colors |c........ and |cn...:, |r, textures |T...|t, links |H...|h
-- and their closing |h, |K...|k, atlases |A...|a; |n becomes a space) in one pass of plain finds, so
-- no input makes it backtrack. Any other "|" is a lone pipe: lone = "double" keeps it as "||" (a
-- literal pipe in chat), anything else drops it. "||" is already a literal pipe and is kept or dropped
-- the same way.
local CLOSERS = { T = "|t", K = "|k", A = "|a", H = "|h" }
function Schema.stripEscapes(text, lone)
  if type(text) ~= "string" then return "" end
  if not text:find("|", 1, true) then return text end
  local pipe = lone == "double" and "||" or ""
  local out, n, pos, len = {}, 0, 1, #text
  local found = {}   -- [closer] = where the next one is (at or after the last search), or false for none left
  local function closerFrom(closer, from)
    local known = found[closer]
    if known == false then return nil end
    if known and known >= from then return known end
    local at = text:find(closer, from, true)
    found[closer] = at or false
    return at
  end
  while pos <= len do
    local bar = text:find("|", pos, true)
    if not bar then n = n + 1; out[n] = text:sub(pos) break end
    if bar > pos then n = n + 1; out[n] = text:sub(pos, bar - 1) end
    local c = text:sub(bar + 1, bar + 1)
    local nextPos
    if c == "|" then
      n = n + 1; out[n] = pipe
      nextPos = bar + 2
    elseif c == "c" then
      local _, stop = text:find("^%x%x%x%x%x%x%x%x", bar + 2)
      if not stop then _, stop = text:find("^n[^:|]*:", bar + 2) end
      if stop then nextPos = stop + 1 end
    elseif c == "r" or c == "h" then
      nextPos = bar + 2
    elseif c == "n" then
      n = n + 1; out[n] = " "
      nextPos = bar + 2
    elseif CLOSERS[c] then
      local at = closerFrom(CLOSERS[c], bar + 2)
      if at then nextPos = at + 2 end
    end
    if not nextPos then   -- a lone pipe
      n = n + 1; out[n] = pipe
      nextPos = bar + 1
    end
    pos = nextPos
  end
  return table.concat(out)
end

-- Whether a scene name begins with a command word.
function Schema.isReservedName(name)
  if type(name) ~= "string" then return false end
  return RESERVED[(Schema.trim(name):match("^(%S+)") or ""):lower()] == true
end

-- The builder's dialect rules as saved: { from, to } each trimmed, without escape codes (a "|" in
-- a rule would make every send of the voice throw) and cut, at most MAX_RULES of them. Rows with a
-- side still empty are kept: they are rows in the builder waiting to be typed into. Returns the
-- rules and how many were dropped over the cap.
local MAX_RULES = 1000
Schema.MAX_RULES = MAX_RULES
function Schema.cleanRules(rules, fromBytes, toBytes)
  local kept, dropped = {}, 0
  if type(rules) ~= "table" then return kept, dropped end
  local function side(v, bytes)
    if type(v) ~= "string" then return "" end
    return Schema.trim(Schema.cut(Schema.trim(Schema.stripEscapes(v, "drop"):gsub("%c", " ")), bytes))
  end
  for _, rule in ipairs(rules) do
    if type(rule) == "table" then
      if #kept < MAX_RULES then
        kept[#kept + 1] = { from = side(rule.from, fromBytes), to = side(rule.to, toBytes) }
      else
        dropped = dropped + 1
      end
    end
  end
  return kept, dropped
end

Schema.MAX_KEEP_WORDS = 40
Schema.MAX_TONGUE_WORDS = 500
Schema.MAX_TONGUE_WORD = 32

-- A list of short words: trimmed, without escape codes, no duplicates. At most maxWords of them.
function Schema.cleanWordList(list, maxWords, maxBytes)
  local kept = {}
  if type(list) ~= "table" then return kept end
  local seen = {}
  for _, item in ipairs(list) do
    if #kept >= maxWords then break end
    if type(item) == "string" then
      local word = Schema.stripEscapes(item, "drop"):gsub("%c", ""):gsub("[%[%]]", "")
      word = Schema.trim(Schema.cut(Schema.trim(word), maxBytes))
      local key = word:lower()
      if word ~= "" and not seen[key] then
        seen[key] = true
        kept[#kept + 1] = word
      end
    end
  end
  return kept
end

-- Which chat channels a voice's dialect applies to: only these keys, each a boolean.
local DIALECT_GROUPS = { "say", "emote", "group", "guild", "whisper", "channel" }
function Schema.cleanDialectChannels(channels)
  local kept = {}
  if type(channels) ~= "table" then return kept end
  for _, group in ipairs(DIALECT_GROUPS) do
    if type(channels[group]) == "boolean" then kept[group] = channels[group] end
  end
  return kept
end

local LORE_TALES_MAX = 9   -- tales a zone may have, numbered from 1
local FRAGMENT_GROUPS = { "lead", "speech", "close" }
-- Bytes in each side of a dialect builder rule: the word or sound, and what it becomes.
local RULE_FROM_BYTES, RULE_TO_BYTES = 40, 80
local MAX_CUSTOM_NAME = 32   -- bytes in the custom dialect's name

-- A finite number: not NaN and not infinite.
local function isNumber(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
local function isString(v) return type(v) == "string" end
local function isBoolean(v) return type(v) == "boolean" end
local function isTable(v) return type(v) == "table" end
-- An emote token as the game names one (WAVE, BATTLE_SHOUT): letters, digits and underscores.
local function isToken(v) return type(v) == "string" and v:match("^[%w_]+$") ~= nil end
Schema.isToken = isToken
local function isId(v)
  return type(v) == "number" and v == math.floor(v) and v >= 1 and v < 2 ^ 53
end

local function note(ctx, kind) ctx.counts[kind] = (ctx.counts[kind] or 0) + 1 end

-- Fill record[key]: a missing value takes the default silently, a wrong-typed one is noted. A table
-- default stands for a fresh empty table each time.
local function field(ctx, record, key, check, default)
  local value = record[key]
  if value == nil then
    if type(default) == "table" then default = {} end
    record[key] = default
  elseif not check(value) then
    if type(default) == "table" then default = {} end
    record[key] = default
    note(ctx, "type")
  end
end

local function clamp(ctx, record, key, lo, hi)
  local value = record[key]
  if value < lo then record[key] = lo; note(ctx, "range")
  elseif value > hi then record[key] = hi; note(ctx, "range") end
end

-- The values in positive-integer key order, and the original keys for parallel lists.
local function array(source)
  local keys = {}
  for k in pairs(source) do
    if type(k) == "number" and k == math.floor(k) and k >= 1 then keys[#keys + 1] = k end
  end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = source[k] end
  return out, keys
end

local function sortedStringKeys(source)
  local keys = {}
  for k in pairs(source) do if isString(k) then keys[#keys + 1] = k end end
  table.sort(keys)
  return keys
end

-- A list field: missing or wrong-typed becomes {} (wrong-typed is noted), otherwise a clean array.
local function list(ctx, record, key)
  local value = record[key]
  if value ~= nil and not isTable(value) then note(ctx, "type") end
  record[key] = isTable(value) and array(value) or {}
  return record[key]
end

-- Each item of items repaired by repair(ctx, item); an unusable one (repair gives nil) is dropped
-- and noted.
local function repairEach(ctx, items, repair)
  local kept = {}
  for _, item in ipairs(items) do
    local fixed = repair(ctx, item)
    if fixed then kept[#kept + 1] = fixed else note(ctx, "dropped") end
  end
  return kept
end

-- The set of valid scene ids in a voice.
local function sceneIdSet(voice)
  local ids = {}
  for _, scene in ipairs(voice.scenes) do
    if isId(scene.id) then ids[scene.id] = true end
  end
  return ids
end

local MAX_FRAGMENTS = 20
local MAX_STEPS = 10

-- One pool of fragment alternatives (lead, speech or close): strings only, each cut to a chat line.
local function repairPool(ctx, pool)
  local kept = {}
  if type(pool) == "table" then
    for _, frag in ipairs(pool) do
      if isString(frag) and #kept < MAX_FRAGMENTS then
        if #frag > MAX_TEXT then frag = Schema.cut(frag, MAX_TEXT); note(ctx, "cut") end
        kept[#kept + 1] = frag
      elseif isString(frag) then
        note(ctx, "dropped")
      end
    end
  end
  return kept
end

-- When a line may be said (Core/Speaker conditions). Unknown keys are dropped; a wrong-typed or
-- out-of-range value drops just that condition.
local function repairConditions(ctx, conditions)
  if conditions == nil then return nil end
  if not isTable(conditions) then note(ctx, "type") return nil end
  local kept = {}
  local function number(key, lo, hi)
    local v = conditions[key]
    if v == nil then return end
    if isNumber(v) then kept[key] = math.max(lo, math.min(hi, math.floor(v))) else note(ctx, "type") end
  end
  number("minLevel", 1, 1000)
  number("moodMin", -100, 100)
  number("moodMax", -100, 100)
  if conditions.combat == "in" or conditions.combat == "out" then kept.combat = conditions.combat
  elseif conditions.combat ~= nil then note(ctx, "type") end
  if conditions.target == "friend" or conditions.target == "enemy" then kept.target = conditions.target
  elseif conditions.target ~= nil then note(ctx, "type") end
  if isBoolean(conditions.metBefore) then kept.metBefore = conditions.metBefore
  elseif conditions.metBefore ~= nil then note(ctx, "type") end
  if next(kept) == nil then return nil end
  return kept
end

local function repairLine(ctx, line)
  if not isTable(line) then return nil end
  field(ctx, line, "text", isString, "")
  if #line.text > MAX_TEXT then line.text = Schema.cut(line.text, MAX_TEXT); note(ctx, "cut") end
  field(ctx, line, "emote", isToken, nil)
  field(ctx, line, "enabled", isBoolean, true)
  if line.fragments ~= nil then
    if not isTable(line.fragments) then
      line.fragments = nil; note(ctx, "type")
    else
      local frags = {}
      for _, group in ipairs(FRAGMENT_GROUPS) do
        if line.fragments[group] ~= nil then
          local pool = repairPool(ctx, line.fragments[group])
          if #pool > 0 then frags[group] = pool end
        end
      end
      line.fragments = next(frags) and frags or nil
    end
  end
  line.conditions = repairConditions(ctx, line.conditions)
  return line
end

-- A scripted step's slash command: "/word" and its arguments, on one line.
function Schema.isCommand(v)
  return type(v) == "string" and v:match("^/[%w_]+") ~= nil and not v:find("[\r\n|]")
end

local MAX_STEP_WAIT = 30   -- seconds before a script step

-- A scene's script: timed steps, each a chat text, an emote token or a slash command, or several.
local function repairScript(ctx, script)
  if script == nil then return nil end
  if not isTable(script) then note(ctx, "type") return nil end
  local kept = {}
  for _, step in ipairs(script) do
    if not isTable(step) or #kept >= MAX_STEPS then
      note(ctx, "dropped")
    else
      local clean = {}
      local wait = isNumber(step.wait) and step.wait or 0
      clean.wait = math.max(0, math.min(MAX_STEP_WAIT, math.floor(wait)))
      if isString(step.text) and step.text ~= "" then
        clean.text = #step.text > MAX_TEXT and Schema.cut(step.text, MAX_TEXT) or step.text
        if #step.text > MAX_TEXT then note(ctx, "cut") end
      end
      if isToken(step.emote) then clean.emote = step.emote end
      if Schema.isCommand(step.command) then
        clean.command = Schema.cut(step.command, MAX_TEXT)
        if #step.command > MAX_TEXT then note(ctx, "cut") end
      end
      if clean.text or clean.emote or clean.command then kept[#kept + 1] = clean else note(ctx, "dropped") end
    end
  end
  return #kept > 0 and kept or nil
end

local function repairScene(ctx, scene)
  if not isTable(scene) then return nil end
  field(ctx, scene, "name", isString, "Scene")
  if scene.channel ~= nil and not (isString(scene.channel) and CHANNELS[scene.channel]) then
    scene.channel = nil; note(ctx, "channel")
  end
  if scene.channel == nil then scene.channel = "SAY" end
  field(ctx, scene, "emote", isToken, nil)
  field(ctx, scene, "cooldown", isNumber, 0)
  clamp(ctx, scene, "cooldown", 0, MAX_COOLDOWN)
  field(ctx, scene, "enabled", isBoolean, true)
  field(ctx, scene, "tags", isTable, {})
  if scene.icon ~= nil and not Schema.isIcon(scene.icon) then scene.icon = nil; note(ctx, "type") end
  -- The roleplay profile's Currently text this scene sets when it is said (optional).
  if scene.currently ~= nil and not isString(scene.currently) then scene.currently = nil; note(ctx, "type") end
  if isString(scene.currently) then
    if scene.currently == "" then scene.currently = nil
    elseif #scene.currently > MAX_TEXT then scene.currently = Schema.cut(scene.currently, MAX_TEXT); note(ctx, "cut") end
  end
  if scene.premade ~= nil and not PREMADES[scene.premade] then scene.premade = nil; note(ctx, "type") end
  -- Gesture echo: when a social gesture moment fires this scene, the matching emote is performed
  -- back (a wave answered with a wave). On by default.
  field(ctx, scene, "echoGesture", isBoolean, true)
  scene.script = repairScript(ctx, scene.script)
  scene.lines = repairEach(ctx, list(ctx, scene, "lines"), repairLine)
  return scene
end

-- Conversational reply rules: { match, sceneId } pairs kept on a scene. The match is a word or
-- phrase heard in chat; the scene is spoken in reply. Repaired at the voice level (repairVoice)
-- where every scene id in the voice is known.
Schema.MAX_REPLIES = 20
Schema.MAX_REPLY_MATCH = 64

local function repairReplies(ctx, scene, sceneIds)
  local replies = scene.replies
  if replies == nil then return end
  if not isTable(replies) then scene.replies = nil; note(ctx, "type") return end
  local kept = {}
  for _, rule in ipairs(replies) do
    if #kept >= Schema.MAX_REPLIES then note(ctx, "dropped") break end
    if isTable(rule) and isString(rule.match) and isId(rule.sceneId) and sceneIds[rule.sceneId] then
      local match = Schema.trim(Schema.cut(rule.match, Schema.MAX_REPLY_MATCH))
      if match ~= "" then
        kept[#kept + 1] = { match = match, sceneId = rule.sceneId, afterScene = rule.afterScene == true or nil }
      else
        note(ctx, "dropped")
      end
    else
      note(ctx, "dropped")
    end
  end
  scene.replies = #kept > 0 and kept or nil
end

local function repairMoment(ctx, moment)
  -- An unknown type is kept (another client may know it); only a non-string type is unusable.
  if not isTable(moment) or not isString(moment.type) then return nil end
  if moment.sceneId ~= nil and not isNumber(moment.sceneId) then moment.sceneId = nil; note(ctx, "type") end
  field(ctx, moment, "chance", isNumber, 30)
  clamp(ctx, moment, "chance", 0, 100)
  field(ctx, moment, "cooldown", isNumber, 60)
  clamp(ctx, moment, "cooldown", 0, MAX_COOLDOWN)
  field(ctx, moment, "enabled", isBoolean, true)
  field(ctx, moment, "icOnly", isBoolean, true)
  field(ctx, moment, "pinned", isBoolean, false)
  -- Priority is optional: absent follows the moment's family (Core/Pacing). An unknown one is dropped.
  if moment.priority ~= nil and moment.priority ~= "urgent" and moment.priority ~= "normal"
      and moment.priority ~= "ambient" then
    moment.priority = nil
    note(ctx, "type")
  end
  field(ctx, moment, "filters", isTable, {})
  for key, value in pairs(moment.filters) do
    if isString(value) and #value > MAX_TEXT then moment.filters[key] = Schema.cut(value, MAX_TEXT); note(ctx, "cut") end
  end
  return moment
end

-- A scene name as the slash command and the lookups need it: trimmed, at most MAX_NAME bytes,
-- not empty and not beginning with a command word.
local function cleanSceneName(ctx, name)
  local clean = Schema.trim(Schema.cut(Schema.trim(name), MAX_NAME))
  if clean == "" then clean = "Scene" end
  if Schema.isReservedName(clean) then clean = Schema.trim(Schema.cut("Scene " .. clean, MAX_NAME)) end
  if clean ~= name then note(ctx, "names") end
  return clean
end

-- name with " n" added, the name cut so the whole stays within MAX_NAME bytes.
local function numbered(name, n)
  local suffix = " " .. n
  return Schema.trim(Schema.cut(name, MAX_NAME - #suffix)) .. suffix
end

-- Scene names unique within a voice, ignoring case as the lookups do: later duplicates get " 2", " 3"...
local function uniqueNames(ctx, scenes)
  local taken = {}
  for _, scene in ipairs(scenes) do
    scene.name = cleanSceneName(ctx, scene.name)
    taken[scene.name:lower()] = true
  end
  local seen = {}
  for _, scene in ipairs(scenes) do
    if seen[scene.name:lower()] then
      local n = 2
      while taken[numbered(scene.name, n):lower()] do n = n + 1 end
      scene.name = numbered(scene.name, n)
      taken[scene.name:lower()] = true
      note(ctx, "names")
    end
    seen[scene.name:lower()] = true
  end
end

local function emptyPage()
  local page = {}
  for i = 1, WHEEL_SLOTS do page[i] = false end
  return page
end

-- An icon: a texture path (a string such as "Interface\\Icons\\INV_Misc_QuestionMark") or a file id.
local MAX_ICON = 200
function Schema.isIcon(v)
  if type(v) == "number" then return isId(v) end
  return type(v) == "string" and v ~= "" and #v <= MAX_ICON and not v:find("[|\n]")
end

local function repairSlot(ctx, slot, sceneIds)
  if slot == false then return false end
  if isTable(slot) then
    if slot.icon ~= nil and not Schema.isIcon(slot.icon) then slot.icon = nil; note(ctx, "type") end
    if slot.kind == "scene" and isId(slot.id) and sceneIds[slot.id] then return slot end
    if slot.kind == "emote" and isToken(slot.token) then return slot end
  end
  note(ctx, "wheel")
  return false
end

local function repairWheel(ctx, voice, sceneIds)
  sceneIds = sceneIds or sceneIdSet(voice)
  if voice.wheel ~= nil and not isTable(voice.wheel) then note(ctx, "type"); voice.wheel = nil end
  if voice.wheel == nil then voice.wheel = {} end
  local wheel = voice.wheel
  field(ctx, wheel, "pages", isTable, {})
  local pages, indices = array(wheel.pages)
  local out = {}
  for i, page in ipairs(pages) do
    if i > WHEEL_PAGES then note(ctx, "wheel"); break end
    local fixed = emptyPage()
    if isTable(page) then
      for slotIndex = 1, WHEEL_SLOTS do
        local slot = page[slotIndex]
        if slot == nil then
          -- A short page is padded (an empty slot is stored as false).
          if next(page) ~= nil then note(ctx, "wheel") end
        else
          fixed[slotIndex] = repairSlot(ctx, slot, sceneIds)
        end
      end
      for k in pairs(page) do
        if not (type(k) == "number" and k >= 1 and k <= WHEEL_SLOTS and k == math.floor(k)) then
          note(ctx, "wheel"); break
        end
      end
    else
      note(ctx, "wheel")
    end
    out[#out + 1] = fixed
  end
  if #out == 0 then out[1] = emptyPage() end
  wheel.pages = out
  -- Page names (optional): names[p] is page p's name or false, for the pages there are.
  local names = {}
  if wheel.names ~= nil and not isTable(wheel.names) then note(ctx, "type") end
  for p = 1, #out do
    local name = isTable(wheel.names) and wheel.names[indices[p]] or false
    if isString(name) and Schema.trim(name) ~= "" then names[p] = Schema.cut(Schema.trim(name), MAX_PAGE_NAME)
    else names[p] = false end
  end
  wheel.names = names
  for k in pairs(wheel) do
    if k ~= "pages" and k ~= "names" then wheel[k] = nil; note(ctx, "wheel") end
  end
end

-- The voice's favorite scenes (sceneKeys[1..10]: a scene id or false), played by the favorite
-- scene keys and listed in the minimap button's menu; and how often each scene and emote was used.
local function repairFavourites(ctx, voice, sceneIds)
  sceneIds = sceneIds or sceneIdSet(voice)
  if voice.sceneKeys ~= nil and not isTable(voice.sceneKeys) then note(ctx, "type") end
  local keys = {}
  for n = 1, Schema.SCENE_KEYS do
    local id = isTable(voice.sceneKeys) and voice.sceneKeys[n] or false
    keys[n] = (isId(id) and sceneIds[id]) and id or false
  end
  voice.sceneKeys = keys
  if voice.usage ~= nil and not isTable(voice.usage) then note(ctx, "type") end
  local usage = isTable(voice.usage) and voice.usage or {}
  local scenes, emotes = {}, {}
  if isTable(usage.scenes) then
    for id, n in pairs(usage.scenes) do
      if isId(id) and sceneIds[id] and isNumber(n) and n > 0 then scenes[id] = math.floor(n) end
    end
  end
  if isTable(usage.emotes) then
    for token, n in pairs(usage.emotes) do
      if isToken(token) and isNumber(n) and n > 0 then emotes[token] = math.floor(n) end
    end
  end
  voice.usage = { scenes = scenes, emotes = emotes }
end

local DEFAULT_DIALECT_CHANNELS = { say = true, emote = true, group = true, guild = true }

local function defaultDialectChannels()
  local channels = {}
  for group, on in pairs(DEFAULT_DIALECT_CHANNELS) do channels[group] = on end
  return channels
end

-- Words written in the old single box become builder rows once, so nothing is lost; the old text
-- is then cleared, or deleting those rows would bring them back on the next login. Under a chosen
-- built-in dialect they stay in the old box, which is still read there, because builder rows
-- apply only under the voice's own dialect; for the same reason a voice with no dialect chosen
-- takes these rows as its own dialect, so it keeps speaking them.
local function moveOldWordsToRules(voice)
  local builtIn = voice.dialect ~= "none" and voice.dialect ~= "custom"
  if builtIn or #voice.dialectWords > 0 or voice.dialectCustom == "" then return end
  if not (ns.Dialect and ns.Dialect.parseRules) then return end
  local old = ns.Dialect.parseRules(Schema.cut(voice.dialectCustom, 3000))
  voice.dialectWords = (Schema.cleanRules(old, RULE_FROM_BYTES, RULE_TO_BYTES))
  if #voice.dialectWords == 0 then return end
  voice.dialectCustom = ""
  if voice.dialect == "none" then
    voice.dialect = "custom"
    if voice.dialectCustomName == "" then voice.dialectCustomName = ns.L.SETTINGS_DIALECT_DEFAULT_NAME end
  end
end

local function repairDialect(ctx, voice)
  local validDialect = function(v)
    return isString(v) and (v == "none" or (ns.Dialect and ns.Dialect.known(v))) and true or false
  end
  field(ctx, voice, "dialect", validDialect, "none")
  field(ctx, voice, "dialectCustom", isString, "")
  field(ctx, voice, "dialectCustomName", isString, "")
  if #voice.dialectCustomName > MAX_CUSTOM_NAME then
    voice.dialectCustomName = Schema.cut(voice.dialectCustomName, MAX_CUSTOM_NAME); note(ctx, "cut")
  end
  -- The dialect builder's rules. A rule with one side still empty is kept (a half-typed row), but
  -- only rules with both sides set are applied by the engine.
  for _, key in ipairs({ "dialectWords", "dialectSounds" }) do
    local kept, dropped = Schema.cleanRules(voice[key], RULE_FROM_BYTES, RULE_TO_BYTES)
    for _ = 1, dropped do note(ctx, "dropped") end
    voice[key] = kept
  end
  moveOldWordsToRules(voice)
  field(ctx, voice, "dialectAccept", isBoolean, false)
  field(ctx, voice, "dialectLive", isBoolean, false)
end

-- The personality whose scenes the voice installed (Personality.lua), or nil. Data saved before it
-- was kept reads it from the voice's untouched personality scenes, which is what it was then.
local function repairInstalledPersonality(ctx, voice)
  local Personality = ns.Personality
  local installed = voice.personalityInstalled
  if installed ~= nil and not (isString(installed) and Personality and Personality.known(installed)) then
    voice.personalityInstalled = nil
    note(ctx, "type")
  end
  if voice.personalityInstalled == nil and Personality then
    voice.personalityInstalled = Personality.installedIn(voice)
  end
end

local function repairVoice(ctx, key, voice)
  if not isTable(voice) then return nil end
  voice.key = key
  field(ctx, voice, "name", isString, key)
  for _, word in ipairs({ "fallbackTarget", "neutralHonorific" }) do
    field(ctx, voice, word, isString, "friend")
    if #voice[word] > MAX_WORD then
      voice[word] = Schema.trim(Schema.cut(voice[word], MAX_WORD))
      note(ctx, "cut")
    end
  end
  repairDialect(ctx, voice)
  field(ctx, voice, "speechDrunk", isBoolean, false)
  field(ctx, voice, "speechHurt", isBoolean, false)
  local manners = { none = true, stutter = true, lisp = true, hiss = true, growl = true }
  field(ctx, voice, "manner", function(v) return isString(v) and manners[v] == true end, "none")
  field(ctx, voice, "mannerLevel", isNumber, 0)
  voice.mannerLevel = math.floor(voice.mannerLevel)
  clamp(ctx, voice, "mannerLevel", 0, 3)
  field(ctx, voice, "keepWords", isTable, {})
  voice.keepWords = Schema.cleanWordList(voice.keepWords, Schema.MAX_KEEP_WORDS, MAX_WORD)
  field(ctx, voice, "tongueOn", isBoolean, false)
  field(ctx, voice, "tongueName", isString, "")
  if #voice.tongueName > MAX_CUSTOM_NAME then
    voice.tongueName = Schema.cut(voice.tongueName, MAX_CUSTOM_NAME)
    note(ctx, "cut")
  end
  voice.tongueName = Schema.trim(voice.tongueName:gsub("[%[%]]", ""))
  field(ctx, voice, "tongueWords", isTable, {})
  voice.tongueWords = Schema.cleanWordList(voice.tongueWords, Schema.MAX_TONGUE_WORDS, Schema.MAX_TONGUE_WORD)
  -- The tongue builder's rules, same shape as the dialect builder's: { from, to } rows, a half-typed
  -- row kept as a row waiting to be typed into, and only rows with both sides set applied.
  field(ctx, voice, "tongueRules", isTable, {})
  local tongueKept, tongueDropped = Schema.cleanRules(voice.tongueRules, RULE_FROM_BYTES, RULE_TO_BYTES)
  for _ = 1, tongueDropped do note(ctx, "dropped") end
  voice.tongueRules = tongueKept
  field(ctx, voice, "personality", function(v) return v == "none" or (isString(v) and ns.Personality ~= nil and ns.Personality.known(v)) end, "none")
  field(ctx, voice, "personalityFromProfile", isBoolean, false)
  field(ctx, voice, "dialectStrength", isNumber, 100)
  clamp(ctx, voice, "dialectStrength", 0, 100)
  voice.dialectStrength = math.floor(voice.dialectStrength)
  if voice.dialectChannels == nil then
    voice.dialectChannels = defaultDialectChannels()
  elseif not isTable(voice.dialectChannels) then
    voice.dialectChannels = defaultDialectChannels()
    note(ctx, "type")
  else
    voice.dialectChannels = Schema.cleanDialectChannels(voice.dialectChannels)
  end
  local profiles = list(ctx, voice, "rpProfiles")
  local names = {}
  for _, profile in ipairs(profiles) do
    if isString(profile) then names[#names + 1] = profile else note(ctx, "dropped") end
  end
  voice.rpProfiles = names
  voice.scenes = repairEach(ctx, list(ctx, voice, "scenes"), repairScene)
  voice.moments = repairEach(ctx, list(ctx, voice, "moments"), repairMoment)
  repairInstalledPersonality(ctx, voice)
  return voice
end

-- Call visit(item) for every scene, line and moment of every voice, in a fixed order: voices by
-- key, each scene followed by its lines, then the voice's moments.
local function forEachRecord(db, visit)
  for _, key in ipairs(sortedStringKeys(db.voices)) do
    local voice = db.voices[key]
    for _, scene in ipairs(voice.scenes) do
      visit(scene)
      for _, line in ipairs(scene.lines) do visit(line) end
    end
    for _, moment in ipairs(voice.moments) do visit(moment) end
  end
end

-- Every id valid and unique across the database; nextId above the highest id.
local function repairIds(ctx, db)
  local settings = db.settings
  local highest = 0
  forEachRecord(db, function(item)
    if isId(item.id) and item.id > highest then highest = item.id end
  end)
  if settings.nextId <= highest then settings.nextId = highest + 1 end

  local seen = {}
  forEachRecord(db, function(item)
    if not isId(item.id) or seen[item.id] then
      item.id = settings.nextId
      settings.nextId = settings.nextId + 1
      note(ctx, "ids")
    end
    seen[item.id] = true
  end)
end

-- The theme names a saved choice may hold. "ellesmere" is only drawn where EllesmereUI is present
-- (UI/Theme.lua falls back to auto elsewhere), so it is kept.
local THEMES = { auto = true, storybook = true, modern = true, blizzard = true, ellesmere = true }
local WINDOW_FIELDS = { x = true, y = true, w = true, h = true, scale = true }
local FAR = 100000   -- no screen is this wide; a position beyond it is not one

-- settings.window = { x, y, w, h, scale }: x and y are the saved position (both or neither; neither
-- means centered), w and h the size, scale the window's own scale.
local function repairWindow(ctx, settings)
  field(ctx, settings, "window", isTable, {})
  local window = settings.window
  for k in pairs(window) do if not WINDOW_FIELDS[k] then window[k] = nil end end
  field(ctx, window, "w", isNumber, 820); clamp(ctx, window, "w", 720, 1400)
  field(ctx, window, "h", isNumber, 520); clamp(ctx, window, "h", 460, 1000)
  field(ctx, window, "scale", isNumber, 1); clamp(ctx, window, "scale", 0.6, 1.5)
  local function placed(v) return isNumber(v) and v > -FAR and v < FAR end
  if not (placed(window.x) and placed(window.y)) then
    if window.x ~= nil or window.y ~= nil then note(ctx, "type") end
    window.x, window.y = nil, nil
  end
end

-- A list of emote tokens kept in settings, at most max long, with no duplicates.
local function repairTokens(ctx, settings, key, max)
  field(ctx, settings, key, isTable, {})
  local kept, seen = {}, {}
  for _, token in ipairs(settings[key]) do
    if isToken(token) and not seen[token] and #kept < max then
      kept[#kept + 1] = token; seen[token] = true
    else
      note(ctx, "dropped")
    end
  end
  settings[key] = kept
end

-- The zone tales heard, for the lore journal: loreHeard[zone] = a sorted list of tale numbers.
local function repairLoreHeard(ctx, settings)
  field(ctx, settings, "loreHeard", isTable, {})
  local heard = {}
  for zone, numbers in pairs(settings.loreHeard) do
    if isString(zone) and isTable(numbers) then
      local kept, seen = {}, {}
      for _, n in ipairs(numbers) do
        if isNumber(n) and n >= 1 and n <= LORE_TALES_MAX and n == math.floor(n) and not seen[n] then
          kept[#kept + 1] = n; seen[n] = true
        end
      end
      if #kept > 0 then table.sort(kept); heard[zone] = kept end
    else
      note(ctx, "dropped")
    end
  end
  settings.loreHeard = heard
end

-- Where the waiting line's card was dragged to: { x, y } near the screen, or nil.
local function repairPrimeCardAt(ctx, settings)
  local at = settings.primeCardAt
  if at ~= nil and not (isTable(at) and isNumber(at.x) and isNumber(at.y)
      and math.abs(at.x) < FAR and math.abs(at.y) < FAR) then
    settings.primeCardAt = nil; note(ctx, "type")
  end
  if settings.primeCardAt then settings.primeCardAt = { x = settings.primeCardAt.x, y = settings.primeCardAt.y } end
end

local function isPacing(v) return PACINGS[v] == true end
local function isTheme(v) return THEMES[v] == true end
local function isWheelTap(v) return v == "play" or v == "stay" end
local QUIET_INSTANCES = { off = true, raid = true, raidpvp = true, all = true }
local function isQuietInstances(v) return QUIET_INSTANCES[v] == true end

local function repairSettings(ctx, db)
  local fresh = db.settings == nil   -- a first install: nothing saved yet
  field(ctx, db, "settings", isTable, {})
  local s = db.settings
  field(ctx, s, "muted", isBoolean, false)
  -- Where automatic lines are held back: off, raids, raids and battlegrounds, or every instance.
  field(ctx, s, "quietInstances", isQuietInstances, "off")
  field(ctx, s, "pacing", isPacing, "moderate")
  -- The player's overall chance under Custom pacing; the presets carry their own (Core/Pacing.lua).
  field(ctx, s, "globalChance", isNumber, 100)
  clamp(ctx, s, "globalChance", 0, 100)
  -- Optional per-family overrides under Custom pacing: { [family] = { chance = 0..100, cooldown = 0..3600 } }.
  if s.customFamilies ~= nil then
    if not isTable(s.customFamilies) then
      s.customFamilies = nil
      note(ctx, "type")
    else
      local validFamilies = { spell = true, combat = true, gather = true, place = true,
        target = true, social = true, alarm = true, routine = true, milestone = true }
      for fam, entry in pairs(s.customFamilies) do
        if not (validFamilies[fam] and isTable(entry) and isNumber(entry.chance) and isNumber(entry.cooldown)) then
          s.customFamilies[fam] = nil
          note(ctx, "type")
        else
          clamp(ctx, entry, "chance", 0, 100)
          clamp(ctx, entry, "cooldown", 0, 3600)
          entry.chance = math.floor(entry.chance + 0.5)
          entry.cooldown = math.floor(entry.cooldown + 0.5)
        end
      end
    end
  end
  s.manualOOC = nil   -- the IC/OOC override is run-time only (Persona); an old saved one is dropped
  field(ctx, s, "primeExpiry", isNumber, PRIME_EXPIRY)
  clamp(ctx, s, "primeExpiry", 1, PRIME_EXPIRY_MAX)
  field(ctx, s, "speakKey", isBoolean, false)
  s.outdoorWait = nil   -- the outdoor wait is no longer a choice: outdoors a line always waits
  field(ctx, s, "nextId", isId, 1)
  field(ctx, s, "nextVoice", isId, 1)
  field(ctx, s, "theme", isTheme, "auto")
  repairWindow(ctx, s)
  -- The minimap button: its angle round the minimap in degrees (0 is east, 90 north), and hidden.
  field(ctx, s, "minimapAngle", isNumber, 225)
  if s.minimapAngle < 0 or s.minimapAngle >= 360 then
    s.minimapAngle = s.minimapAngle % 360
    note(ctx, "range")
  end
  field(ctx, s, "minimapHidden", isBoolean, false)
  -- The first-run welcome on the scene page has been shown on this account.
  field(ctx, s, "seenWelcome", isBoolean, false)
  field(ctx, s, "wheelScale", isNumber, 1); clamp(ctx, s, "wheelScale", 0.6, 1.5)
  -- Debug messages in chat (Core/Debug.lua).
  field(ctx, s, "debug", isBoolean, false)
  -- Close the window when combat starts, and open it again when combat ends (UI/Window.lua).
  field(ctx, s, "hideInCombat", isBoolean, true)
  -- The emote browser's favorites and recently used emotes (Core/EmoteBook.lua): lists of tokens.
  repairTokens(ctx, s, "emoteFavourites", 40)
  repairTokens(ctx, s, "emoteRecent", 8)
  -- A quick tap of the wheel key: "play" plays the suggestion, "stay" keeps the wheel open for a click.
  field(ctx, s, "wheelTap", isWheelTap, "play")
  -- The ring of page names inside the wheel, where a voice's wheel has more than one page.
  field(ctx, s, "wheelPageRing", isBoolean, true)
  field(ctx, s, "reduceMotion", isBoolean, false)
  -- The card that shows a line waiting for a key press (UI/PrimeCard.lua), and where it was dragged.
  field(ctx, s, "primeCard", isBoolean, true)
  repairPrimeCardAt(ctx, s)
  -- The version whose "What's new" note was last shown (UI/News.lua).
  field(ctx, s, "newsSeen", isString, "")
  -- Only a first install is offered the setup; data saved by an earlier version counts as set up.
  field(ctx, s, "setupDone", isBoolean, not fresh)
  repairLoreHeard(ctx, s)
  -- Plays (Core/Stage.lua): whether a play's lines go out in the voice's accent, and where the
  -- prompter was dragged to.
  field(ctx, s, "stageAccent", isBoolean, false)
  field(ctx, s, "stageTongue", isBoolean, false)
  local at = s.stagePrompterAt
  if at ~= nil and not (isTable(at) and isNumber(at.x) and isNumber(at.y)
      and math.abs(at.x) < FAR and math.abs(at.y) < FAR) then
    s.stagePrompterAt = nil; note(ctx, "type")
  end
  if s.stagePrompterAt then s.stagePrompterAt = { x = s.stagePrompterAt.x, y = s.stagePrompterAt.y } end
  field(ctx, s, "nextPlay", isId, 1)
  field(ctx, s, "nextShowing", isId, 1)
  -- Favors (Core/Favours.lua): the buff back card, where it was dragged, and the next id.
  field(ctx, s, "buffBack", isBoolean, true)
  field(ctx, s, "services", isBoolean, true)   -- offer water, portals and summons asked for (Core/Services.lua)
  local back = s.buffBackAt
  if back ~= nil and not (isTable(back) and isNumber(back.x) and isNumber(back.y)
      and math.abs(back.x) < FAR and math.abs(back.y) < FAR) then
    s.buffBackAt = nil; note(ctx, "type")
  end
  if s.buffBackAt then s.buffBackAt = { x = s.buffBackAt.x, y = s.buffBackAt.y } end
  field(ctx, s, "nextFavour", isId, 1)
  field(ctx, s, "blessings", isTable, {})
  for class, id in pairs(s.blessings) do
    if not (isString(class) and class:match("^%u+$") and isId(id)) then s.blessings[class] = nil; note(ctx, "type") end
  end
end

-- The account's plays (Core/Play.lua): { id, name, roles, rows }, each cleaned as a play from
-- anywhere is, with a unique id and a name.
local MAX_PLAYS = 100
local function repairPlays(ctx, db)
  field(ctx, db, "plays", isTable, {})
  local kept, seen = {}, {}
  local highest = 0
  for _, raw in ipairs(db.plays) do
    local play = #kept < MAX_PLAYS and isTable(raw) and ns.Play and ns.Play.clean(raw) or nil
    if play then
      play.id = isId(raw.id) and not seen[raw.id] and raw.id or nil
      play.name = isString(raw.name) and ns.Play.cleanName(raw.name) or ""
      if play.name == "" then play.name = "Play"; note(ctx, "names") end
      if play.id then seen[play.id] = true; if play.id > highest then highest = play.id end end
      kept[#kept + 1] = play
    else
      note(ctx, "dropped")
    end
  end
  local settings = db.settings
  if settings.nextPlay <= highest then settings.nextPlay = highest + 1 end
  for _, play in ipairs(kept) do
    if not play.id then
      play.id = settings.nextPlay
      settings.nextPlay = settings.nextPlay + 1
      note(ctx, "ids")
    end
  end
  db.plays = kept
end

-- Plays put on the calendar (Core/StageCalendar.lua): { id, owner, playId, title, at, kind, names,
-- mods, via, seen }, at most MAX_SHOWINGS. One that does not read as a showing is dropped.
local MAX_SHOWINGS = 50
local MAX_GUESTS = 100
local SHOWING_KINDS = { players = true, guild = true }
local SHOWING_WAYS = { ultimate = true, game = true }

local function isCalendarTime(at)
  if not isTable(at) then return false end
  for _, key in ipairs({ "year", "month", "day", "hour", "minute" }) do
    if not isId(at[key]) and at[key] ~= 0 then return false end
  end
  return at.month >= 1 and at.month <= 12 and at.day >= 1 and at.day <= 31 and at.hour <= 23 and at.minute <= 59
end

local function names(list)
  local out = {}
  if not isTable(list) then return out end
  for _, name in ipairs(list) do
    if isString(name) and name ~= "" and #name <= 64 and #out < MAX_GUESTS then out[#out + 1] = name end
  end
  return out
end

local function repairShowing(raw)
  if not (isTable(raw) and isId(raw.id) and isString(raw.owner) and isString(raw.title) and raw.title ~= ""
      and isCalendarTime(raw.at) and SHOWING_KINDS[raw.kind] and SHOWING_WAYS[raw.via]) then
    return nil
  end
  local at = raw.at
  return {
    id = raw.id, owner = raw.owner, playId = isId(raw.playId) and raw.playId or nil,
    title = Schema.cut(raw.title, 31), kind = raw.kind, via = raw.via, seen = raw.seen == true,
    at = { year = at.year, month = at.month, day = at.day, hour = at.hour, minute = at.minute },
    names = names(raw.names), mods = names(raw.mods),
  }
end

local function repairShowings(ctx, db)
  field(ctx, db, "showings", isTable, {})
  local kept, seen = {}, {}
  for _, raw in ipairs(db.showings) do
    local showing = #kept < MAX_SHOWINGS and repairShowing(raw) or nil
    if showing and not seen[showing.id] then
      seen[showing.id] = true
      kept[#kept + 1] = showing
      if showing.id >= db.settings.nextShowing then db.settings.nextShowing = showing.id + 1 end
    else
      note(ctx, "dropped")
    end
  end
  db.showings = kept
end

-- Favors (Core/Favours.lua): { id, owner, kind, name, target, buff, gave, at, state }, the newest
-- MAX_FAVOURS of each character. One that does not read as a favor is dropped.
local MAX_FAVOURS = 300
local FAVOUR_KINDS = { buff = true, rez = true, cure = true }
local FAVOUR_STATES = { owed = true, returned = true, letgo = true, thanked = true }

local function repairFavour(raw)
  if not (isTable(raw) and isId(raw.id) and isString(raw.owner) and FAVOUR_KINDS[raw.kind]
      and isString(raw.name) and raw.name ~= "" and isNumber(raw.at) and FAVOUR_STATES[raw.state]) then
    return nil
  end
  local function text(v) return isString(v) and v ~= "" and Schema.cut(v, 64) or nil end
  return { id = raw.id, owner = raw.owner, kind = raw.kind, name = Schema.cut(raw.name, 64),
    target = text(raw.target) or Schema.cut(raw.name, 64), buff = text(raw.buff), gave = text(raw.gave),
    at = raw.at, state = raw.state }
end

local function repairFavours(ctx, db)
  field(ctx, db, "favours", isTable, {})
  local kept, seen, perOwner = {}, {}, {}
  local raws = db.favours
  -- From the newest back, so each character keeps its newest; reversed in place to preserve order.
  for i = #raws, 1, -1 do
    local favour = repairFavour(raws[i])
    if favour and not seen[favour.id] and (perOwner[favour.owner] or 0) < MAX_FAVOURS then
      seen[favour.id] = true
      perOwner[favour.owner] = (perOwner[favour.owner] or 0) + 1
      kept[#kept + 1] = favour
      if favour.id >= db.settings.nextFavour then db.settings.nextFavour = favour.id + 1 end
    else
      note(ctx, "dropped")
    end
  end
  local lo, hi = 1, #kept
  while lo < hi do kept[lo], kept[hi] = kept[hi], kept[lo]; lo, hi = lo + 1, hi - 1 end
  db.favours = kept
end

-- What the game blocked (Core/Debug.lua): diagnostics, the newest first, at most MAX_DIAGNOSTICS,
-- each { event, func, during, at, date, build, flavor, combat, lasting }; and blocked[build][name]
-- = true for each feature the game forbade on a client build.
local MAX_DIAGNOSTICS = 20
local DIAGNOSTIC_TEXT = { "event", "func", "during", "date", "build", "flavor" }

local function repairDiagnostics(ctx, db)
  field(ctx, db, "diagnostics", isTable, {})
  local kept = {}
  for _, record in ipairs(db.diagnostics) do
    if isTable(record) and isString(record.event) then
      if #kept < MAX_DIAGNOSTICS then
        local clean = { at = isNumber(record.at) and record.at or nil, combat = record.combat == true or nil,
          lasting = record.lasting == true or nil }
        for _, key in ipairs(DIAGNOSTIC_TEXT) do
          if isString(record[key]) then clean[key] = Schema.cut(record[key], MAX_TEXT) end
        end
        kept[#kept + 1] = clean
      end
    else
      note(ctx, "dropped")
    end
  end
  db.diagnostics = kept
  field(ctx, db, "blocked", isTable, {})
  local blocked = {}
  for build, names in pairs(db.blocked) do
    if isString(build) and isTable(names) then
      local list = {}
      for name, on in pairs(names) do
        if isString(name) and on == true then list[name] = true else note(ctx, "dropped") end
      end
      blocked[build] = list
    else
      note(ctx, "dropped")
    end
  end
  db.blocked = blocked
end

-- The saved data's version, which says which one-off migrations it has had. 2: builder rules apply
-- only under the voice's own dialect. 3: a line waits 20 seconds by default, not 8.
-- 4: scenes gained echoGesture (default true) and replies (conversational reply rules).
-- 5: afterScene is optional. A rule from an older voice still listens to everyone.
local DATA_VERSION = 5

-- Once, from version 1: builder rules were then spoken whatever the dialect, so a voice with usable
-- rules and no dialect chosen spoke them. It keeps speaking them as its own dialect. Only once, so
-- a voice switched off since stays off.
local function rulesAsOwnDialect(voice)
  if voice.dialect ~= "none" then return end
  local usable = false
  for _, key in ipairs({ "dialectWords", "dialectSounds" }) do
    for _, rule in ipairs(voice[key]) do
      if rule.from ~= "" and rule.to ~= "" then usable = true end
    end
  end
  if not usable then return end
  voice.dialect = "custom"
  if voice.dialectCustomName == "" then voice.dialectCustomName = ns.L.SETTINGS_DIALECT_DEFAULT_NAME end
end

local function repairDb(ctx, db)
  if not isTable(db) then
    if db ~= nil then note(ctx, "reset") end
    db = {}
  end
  field(ctx, db, "version", isNumber, 1)
  local fromVersion = db.version
  repairSettings(ctx, db)
  repairDiagnostics(ctx, db)
  repairPlays(ctx, db)
  repairShowings(ctx, db)
  repairFavours(ctx, db)

  field(ctx, db, "voices", isTable, {})
  local voices = {}
  for _, key in ipairs(sortedStringKeys(db.voices)) do
    local fixed = repairVoice(ctx, key, db.voices[key])
    if fixed then voices[key] = fixed else note(ctx, "dropped") end
  end
  for k in pairs(db.voices) do if not isString(k) then note(ctx, "dropped") end end
  db.voices = voices
  if fromVersion < 2 then
    for _, key in ipairs(sortedStringKeys(voices)) do rulesAsOwnDialect(voices[key]) end
  end
  -- Once, from before version 3: a wait still at the old default of 8 seconds, which was easy to
  -- miss, moves to the new default. Any other wait was chosen, so it stays.
  if fromVersion < 3 and db.settings.primeExpiry == 8 then db.settings.primeExpiry = PRIME_EXPIRY end
  if fromVersion < DATA_VERSION then db.version = DATA_VERSION end

  repairIds(ctx, db)
  for _, key in ipairs(sortedStringKeys(voices)) do
    local voice = voices[key]
    uniqueNames(ctx, voice.scenes)
    local sceneIds = sceneIdSet(voice)
    for _, scene in ipairs(voice.scenes) do repairReplies(ctx, scene, sceneIds) end
    repairWheel(ctx, voice, sceneIds)
    repairFavourites(ctx, voice, sceneIds)
  end

  field(ctx, db, "chars", isTable, {})
  local chars = {}
  for name, voiceKey in pairs(db.chars) do
    if isString(name) and isString(voiceKey) and voices[voiceKey] then chars[name] = voiceKey
    else note(ctx, "chars") end
  end
  db.chars = chars
  return db
end

local PLACE_KINDS = { world = true, dungeon = true, raid = true, pvp = true }

local function isCount(value)
  return isNumber(value) and value >= 0 and value == math.floor(value)
end

local function repairCounts(ctx, counts)
  for deed, count in pairs(counts) do
    if not (isString(deed) and isCount(count)) then counts[deed] = nil; note(ctx, "type") end
  end
end

local function repairCharDb(ctx, charDb)
  if not isTable(charDb) then
    if charDb ~= nil then note(ctx, "reset") end
    charDb = {}
  end
  field(ctx, charDb, "steps", isNumber, 0)
  field(ctx, charDb, "kills", isNumber, 0)          -- kills all session counts together, kept for good
  field(ctx, charDb, "sessionKills", isNumber, 0)   -- this login's kills; reset at login (Combat)
  field(ctx, charDb, "memory", isTable, {})         -- people met, by qualified name (Core/Memory)
  field(ctx, charDb, "metRP", isTable, {})
  field(ctx, charDb, "grouped", isTable, {})        -- party or raid members already counted as met (Core/Memory)
  -- Goals (Core/Achievements.lua): counts of deeds, the goals reached, and this week's record.
  for _, key in ipairs({ "deeds", "goals" }) do field(ctx, charDb, key, isTable, {}) end
  repairCounts(ctx, charDb.deeds)
  for key, reached in pairs(charDb.goals) do
    if not (isString(key) and reached == true) then charDb.goals[key] = nil; note(ctx, "type") end
  end
  local week = charDb.week
  if week ~= nil and not (isTable(week) and isNumber(week.number) and isTable(week.counts)) then
    charDb.week = nil; note(ctx, "type")
  elseif week then
    repairCounts(ctx, week.counts)
    field(ctx, week, "streak", isCount, 0)
    field(ctx, week, "done", isBoolean, false)
  end
  -- The people each deed was done for or by, so a goal of 10 people counts ten people.
  field(ctx, charDb, "people", isTable, {})
  local function repairPeople(people)
    for deed, names in pairs(people) do
      if not (isString(deed) and isTable(names)) then people[deed] = nil; note(ctx, "type")
      else
        for name, seen in pairs(names) do
          if not (isString(name) and seen == true) then names[name] = nil; note(ctx, "type") end
        end
      end
    end
  end
  repairPeople(charDb.people)
  if charDb.week then
    if not isTable(charDb.week.people) then charDb.week.people = {} end
    repairPeople(charDb.week.people)
  end
  -- The voice picked for each kind of place (Core/Places.lua): world, dungeon, raid, pvp.
  field(ctx, charDb, "placeVoices", isTable, {})
  for kind, key in pairs(charDb.placeVoices) do
    if not (PLACE_KINDS[kind] and isString(key)) then charDb.placeVoices[kind] = nil; note(ctx, "type") end
  end
  -- The kind of place at the last look, so a /reload is no change of place.
  if charDb.lastPlace ~= nil and not PLACE_KINDS[charDb.lastPlace] then charDb.lastPlace = nil; note(ctx, "type") end
  field(ctx, charDb, "tongueLearn", isBoolean, true)
  field(ctx, charDb, "tongueFluency", isTable, {})
  local fluency = {}
  for name, value in pairs(charDb.tongueFluency) do
    if isString(name) and isNumber(value) then
      if value < 0 then value = 0 elseif value > 100 then value = 100 end
      fluency[name] = value
    else
      note(ctx, "type")
    end
  end
  charDb.tongueFluency = fluency
  return charDb
end

-- One record at a time, for data that arrives from outside (an imported pack). Each returns the
-- repaired record, or nil when it is unusable.
function Schema.cleanScene(scene)
  local ctx = { counts = {} }
  return repairScene(ctx, scene)
end

function Schema.cleanMoment(moment)
  local ctx = { counts = {} }
  return repairMoment(ctx, moment)
end

-- Accepts anything; returns tables of the shared shape and a list of locale-formatted notes.
function Schema.repair(db, charDb)
  local ctx = { counts = {} }
  db = repairDb(ctx, db)
  charDb = repairCharDb(ctx, charDb)
  local notes = {}
  for _, kind in ipairs(NOTE_ORDER) do
    if ctx.counts[kind] then notes[#notes + 1] = ns.L(NOTE_KEYS[kind], ctx.counts[kind]) end
  end
  return db, charDb, notes
end

ns.Schema = Schema
