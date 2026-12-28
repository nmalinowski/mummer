local _, ns = ...

-- Text import and export. A pack is shared between strangers, so decoding is a security boundary:
-- it parses characters and never executes them. Lua 5.1 only.
--
-- Grammar after the "!Mummer:1!" prefix:
--   value  = table | string | number | "true" | "false"
--   table  = "{" [ item { "," item } ] "}"        item = value | (string | number) "=" value
--   string = '"' ... '"' with \\ \" \n \r \t and \ddd (three decimal digits) escapes
-- Positional values count 1, 2, 3...; every other key is written out. Line breaks are ignored
-- everywhere because the encoder never writes a raw one.
local Pack = {}

local VERSION = 1
local PREFIX = "!Mummer:"
local MAX_BYTES = 200000
local MAX_DEPTH = 12
local MAX_WHEEL_PAGES = 10
local WHEEL_SLOTS = 8
local MAX_NAME = 64
local MAX_FILTER = 255   -- bytes in one filter string
local MAX_TEXT = 255     -- bytes in a line
local MAX_SCENES = 500
local MAX_LINES = 200    -- per scene
local MAX_MOMENTS = 2000
local MAX_TYPE = 64      -- bytes in a moment type
local MAX_CUSTOM_NAME = 32   -- bytes in the custom dictionary's name, as the saved data holds it
-- Bytes in each side of a dialect builder rule: the word or sound, and what it becomes.
local RULE_FROM_BYTES, RULE_TO_BYTES = 40, 80

local function L(key, ...) return ns.L(key, ...) end

-- Encoding ---------------------------------------------------------------

local ESCAPES = { ["\\"] = "\\\\", ['"'] = '\\"', ["\n"] = "\\n", ["\r"] = "\\r", ["\t"] = "\\t" }

local function encodeString(s)
  return '"' .. s:gsub('[%c\\"]', function(c)
    return ESCAPES[c] or string.format("\\%03d", c:byte())
  end) .. '"'
end

-- Integers carry no decimal point; other numbers keep all 17 digits, with "." whatever the locale.
local function encodeNumber(n)
  if n ~= n or n == math.huge or n == -math.huge then error("number", 0) end
  if n == 0 then return "0" end
  if n == math.floor(n) and n > -1e15 and n < 1e15 then return (string.format("%.0f", n)) end
  return (string.format("%.17g", n):gsub(",", "."))
end

local function keyLess(a, b)
  local ta, tb = type(a), type(b)
  if ta ~= tb then return ta == "number" end
  return a < b
end

local encodeValue

-- A table's positional run 1..n is written bare; every other key is written "key=value", sorted so
-- the same table always encodes the same way.
local function encodeTable(value, depth, out)
  if depth >= MAX_DEPTH then error("depth", 0) end
  local run = 0
  while value[run + 1] ~= nil do run = run + 1 end
  local keys = {}
  for k in pairs(value) do
    local keyType = type(k)
    if keyType ~= "string" and keyType ~= "number" then error("key", 0) end
    if not (keyType == "number" and k == math.floor(k) and k >= 1 and k <= run) then keys[#keys + 1] = k end
  end
  table.sort(keys, keyLess)
  out[#out + 1] = "{"
  local first = true
  for i = 1, run do
    if not first then out[#out + 1] = "," end
    first = false
    encodeValue(value[i], depth + 1, out)
  end
  for _, k in ipairs(keys) do
    if not first then out[#out + 1] = "," end
    first = false
    out[#out + 1] = type(k) == "string" and encodeString(k) or encodeNumber(k)
    out[#out + 1] = "="
    encodeValue(value[k], depth + 1, out)
  end
  out[#out + 1] = "}"
end

encodeValue = function(value, depth, out)
  local valueType = type(value)
  if valueType == "string" then out[#out + 1] = encodeString(value)
  elseif valueType == "number" then out[#out + 1] = encodeNumber(value)
  elseif valueType == "boolean" then out[#out + 1] = value and "true" or "false"
  elseif valueType == "table" then encodeTable(value, depth, out)
  else
    error("type", 0)
  end
end

-- Tables of strings, numbers, booleans and nested tables only; returns nil for anything else.
function Pack.encode(value)
  local out = { PREFIX .. VERSION .. "!" }
  local ok = pcall(encodeValue, value, 0, out)
  if not ok then return nil end
  return table.concat(out)
end

-- Decoding ---------------------------------------------------------------

local DAMAGED = {}   -- thrown by the parser; never leaves Pack.decode

local BYTE_QUOTE, BYTE_COMMA, BYTE_EQUALS = 34, 44, 61          -- " , =
local BYTE_OPEN_BRACE, BYTE_CLOSE_BRACE = 123, 125              -- { }

local function parseBody(s)
  local pos = 1
  local function fail() error(DAMAGED, 0) end
  local function skip() pos = s:find("[^ \t]", pos) or (#s + 1) end

  local function parseString()
    local parts, start = {}, pos + 1
    while true do
      local i = s:find('["\\]', start)
      if not i then fail() end
      parts[#parts + 1] = s:sub(start, i - 1)
      if s:byte(i) == BYTE_QUOTE then
        pos = i + 1
        return table.concat(parts)
      end
      local c = s:sub(i + 1, i + 1)
      if c == "\\" or c == '"' then parts[#parts + 1] = c; start = i + 2
      elseif c == "n" then parts[#parts + 1] = "\n"; start = i + 2
      elseif c == "r" then parts[#parts + 1] = "\r"; start = i + 2
      elseif c == "t" then parts[#parts + 1] = "\t"; start = i + 2
      else
        local digits = s:match("^%d%d%d", i + 1)
        local byte = digits and tonumber(digits)
        if not byte or byte > 255 then fail() end
        parts[#parts + 1] = string.char(byte)
        start = i + 4
      end
    end
  end

  local function parseNumber()
    local token = s:match("^[%d%.eE%+%-]+", pos)
    if not token then fail() end
    -- A locale that writes decimals with a comma cannot read "." (and the reverse), so try both.
    local n = tonumber(token) or tonumber((token:gsub("%.", ",")))
    if not n or n ~= n or n == math.huge or n == -math.huge then fail() end
    pos = pos + #token
    return n
  end

  local parseValue

  local function parseTable(depth)
    if depth > MAX_DEPTH then fail() end
    pos = pos + 1
    local result, count = {}, 0
    skip()
    if s:byte(pos) == BYTE_CLOSE_BRACE then pos = pos + 1; return result end
    while true do
      skip()
      local item = parseValue(depth)
      skip()
      if s:byte(pos) == BYTE_EQUALS then
        local keyType = type(item)
        if keyType ~= "string" and keyType ~= "number" then fail() end
        pos = pos + 1
        skip()
        local value = parseValue(depth)
        if result[item] ~= nil then fail() end
        result[item] = value
        skip()
      else
        count = count + 1
        if result[count] ~= nil then fail() end
        result[count] = item
      end
      local c = s:byte(pos)
      if c == BYTE_COMMA then pos = pos + 1
      elseif c == BYTE_CLOSE_BRACE then pos = pos + 1; return result
      else fail() end
    end
  end

  parseValue = function(depth)
    local c = s:byte(pos)
    if c == BYTE_OPEN_BRACE then return parseTable(depth + 1)
    elseif c == BYTE_QUOTE then return parseString()
    elseif s:sub(pos, pos + 3) == "true" then pos = pos + 4; return true
    elseif s:sub(pos, pos + 4) == "false" then pos = pos + 5; return false
    elseif c then return parseNumber() end
    fail()
  end

  skip()
  if s:byte(pos) ~= BYTE_OPEN_BRACE then fail() end
  local value = parseValue(0)
  skip()
  if pos <= #s then fail() end
  return value
end

-- Returns the table, or nil and a message. Never throws and never runs anything from the text.
function Pack.decode(text)
  if type(text) ~= "string" then return nil, L("PACK_NOT_OURS") end
  if #text > MAX_BYTES then return nil, L("PACK_TOO_BIG") end
  text = text:gsub("[\r\n]", "")
  local first = text:find("[^ \t]")
  if not first then return nil, L("PACK_NOT_OURS") end
  text = text:sub(first, text:match("^.*()[^ \t]"))
  local version, body = text:match("^" .. PREFIX .. "(%d+)!(.*)$")
  if not version then return nil, L("PACK_NOT_OURS") end
  version = tonumber(version)
  if version > VERSION then return nil, L("PACK_NEWER") end
  if version < 1 then return nil, L("PACK_NOT_OURS") end
  local ok, value = pcall(parseBody, body)
  if not ok or type(value) ~= "table" then return nil, L("PACK_DAMAGED") end
  return value
end

-- Export -----------------------------------------------------------------

local function tagList(tags)
  local out = {}
  if type(tags) == "table" then
    for _, tag in ipairs(tags) do if type(tag) == "string" then out[#out + 1] = tag end end
  end
  return out
end

local function sceneRecord(scene)
  local record = {
    name = scene.name, channel = scene.channel, emote = scene.emote, cooldown = scene.cooldown,
    enabled = scene.enabled, tags = tagList(scene.tags), script = scene.script, lines = {},
    icon = scene.icon, currently = scene.currently, echoGesture = scene.echoGesture,
  }
  for i, line in ipairs(scene.lines) do
    record.lines[i] = { text = line.text, emote = line.emote, enabled = line.enabled,
                        fragments = line.fragments, conditions = line.conditions }
  end
  return record
end

local function momentRecord(moment, sceneName)
  return {
    type = moment.type, scene = sceneName, chance = moment.chance, cooldown = moment.cooldown,
    enabled = moment.enabled, icOnly = moment.icOnly, pinned = moment.pinned, priority = moment.priority,
    filters = moment.filters,
  }
end

-- A pack's text, or nil and a message naming the limit when it holds more than import takes
-- (oversized, Pack.decode): a pack nobody could import is never made.
local function exportPack(record)
  if #record.scenes > MAX_SCENES then return nil, L("PACK_EXPORT_SCENES", #record.scenes) end
  for _, scene in ipairs(record.scenes) do
    if #scene.lines > MAX_LINES then return nil, L("PACK_EXPORT_LINES", scene.name, #scene.lines) end
  end
  if #record.moments > MAX_MOMENTS then return nil, L("PACK_EXPORT_MOMENTS", #record.moments) end
  local text = Pack.encode(record)
  if text and #text > MAX_BYTES then return nil, L("PACK_EXPORT_BYTES") end
  return text
end

function Pack.exportScene(sceneId)
  local scene = ns.Store.scene(sceneId)
  if not scene then return nil, L("SCENE_MISSING") end
  local moments = {}
  for _, moment in ipairs(ns.Store.momentsFor(scene.id)) do
    moments[#moments + 1] = momentRecord(moment, scene.name)
  end
  return exportPack({ kind = "scene", scenes = { sceneRecord(scene) }, moments = moments })
end

function Pack.exportVoice(voiceKey)
  local voice = ns.Store.voiceByKey(voiceKey)
  if not voice then return nil, L("VOICE_MISSING") end
  local names, scenes, moments, pages, pageNames = {}, {}, {}, {}, {}
  for i, scene in ipairs(voice.scenes) do
    names[scene.id] = scene.name
    scenes[i] = sceneRecord(scene)
  end
  -- Like wheel slots, replies use names inside this voice, never another account's ids.
  for i, scene in ipairs(voice.scenes) do
    for _, rule in ipairs(scene.replies or {}) do
      if names[rule.sceneId] then
        local replies = scenes[i].replies or {}
        replies[#replies + 1] = { match = rule.match, scene = names[rule.sceneId], afterScene = rule.afterScene }
        scenes[i].replies = replies
      end
    end
  end
  for i, moment in ipairs(voice.moments) do
    moments[i] = momentRecord(moment, moment.sceneId and names[moment.sceneId] or nil)
  end
  for p, page in ipairs(voice.wheel.pages) do
    pages[p] = {}
    for s = 1, WHEEL_SLOTS do
      local slot = page[s]
      if slot and slot.kind == "scene" and names[slot.id] then pages[p][s] = { kind = "scene", scene = names[slot.id] }
      elseif slot and slot.kind == "emote" then pages[p][s] = { kind = "emote", token = slot.token }
      else pages[p][s] = false end
      if pages[p][s] and slot.icon ~= nil then pages[p][s].icon = slot.icon end
    end
    local pageName = voice.wheel.names and voice.wheel.names[p]
    pageNames[p] = type(pageName) == "string" and pageName or false
  end
  return exportPack({
    kind = "voice", name = voice.name, fallbackTarget = voice.fallbackTarget,
    neutralHonorific = voice.neutralHonorific, dialect = voice.dialect,
    dialectCustom = voice.dialectCustom, dialectCustomName = voice.dialectCustomName, dialectAccept = voice.dialectAccept,
    dialectLive = voice.dialectLive,
    dialectWords = voice.dialectWords, dialectSounds = voice.dialectSounds,
    dialectStrength = voice.dialectStrength, dialectChannels = voice.dialectChannels,
    speechDrunk = voice.speechDrunk, speechHurt = voice.speechHurt,
    manner = voice.manner, mannerLevel = voice.mannerLevel, keepWords = voice.keepWords,
    tongueOn = voice.tongueOn, tongueName = voice.tongueName, tongueWords = voice.tongueWords,
    tongueRules = voice.tongueRules,
    personality = voice.personality, personalityFromProfile = voice.personalityFromProfile,
    scenes = scenes, moments = moments, wheel = { pages = pages, names = pageNames },
  })
end

-- Import -----------------------------------------------------------------

local function str(v) return type(v) == "string" and v or nil end

-- Control characters cannot be sent in chat; they become spaces.
local function plain(s) return (s:gsub("%c", " ")) end

local function trim(s) return ns.Schema.trim(s) end

-- Escape codes go, as they do from the window's edits: a pack is written by strangers.
local function noEscapes(s) return ns.Schema.stripEscapes(s, "drop") end

-- A scene name as the pack's own lookups see it: cut, escape codes and control characters gone, trimmed.
local function cleanText(raw)
  return trim(ns.Schema.cut(trim(plain(noEscapes(str(raw) or ""))), MAX_NAME))
end

local function nameKey(raw) return cleanText(raw):lower() end

-- Free text a voice carries (fallback target, neutral honorific, the custom dictionary and its name):
-- cleaned as lines are, without escape codes, at most maxBytes (a line's length by default); nil when empty.
local function cleanWord(raw, maxBytes)
  local text = trim(ns.Schema.cut(trim(plain(noEscapes(str(raw) or ""))), maxBytes or MAX_TEXT))
  if text ~= "" then return text end
end

local function copyPlain(v, depth)
  if type(v) ~= "table" or depth > MAX_DEPTH then return {} end
  local out = {}
  for k, item in pairs(v) do
    local keyType, itemType = type(k), type(item)
    if keyType == "string" or keyType == "number" then
      if itemType == "table" then out[k] = copyPlain(item, depth + 1)
      elseif itemType == "string" then out[k] = ns.Schema.cut(item, MAX_FILTER)
      elseif itemType == "number" or itemType == "boolean" then out[k] = item end
    end
  end
  return out
end

local function cleanLines(raw)
  local lines = {}
  if type(raw) ~= "table" then return lines end
  for _, item in ipairs(raw) do
    if type(item) == "table" then
      local text = trim(plain(str(item.text) or ""))
      local emote = str(item.emote)
      if emote == "" then emote = nil end
      local fragments = copyPlain(item.fragments, 1)
      if next(fragments) == nil then fragments = nil end
      if text ~= "" or emote or fragments then
        lines[#lines + 1] = { text = text, emote = emote, enabled = item.enabled,
                              fragments = fragments, conditions = copyPlain(item.conditions, 1) }
      end
    end
  end
  return lines
end

-- The old one-box dictionary ("word = replacement" per row or comma): cleaned as the window keeps
-- it, its row breaks kept (each row is a rule), at most MAX_TEXT bytes.
local function cleanCustom(raw)
  local text = noEscapes(str(raw) or ""):gsub("\r\n?", "\n")
  text = text:gsub("%c", function(c) return c == "\n" and c or " " end)
  return trim(ns.Schema.cut(trim(text), MAX_TEXT))
end

local function cleanTags(raw)
  local tags = {}
  for _, tag in ipairs(tagList(raw)) do
    tag = trim(plain(noEscapes(tag)))
    if tag ~= "" then tags[#tags + 1] = tag end
  end
  return tags
end

-- Whether a script step's text would read as a slash command in the script box: a row starting
-- with "/", after any wait in front of it ("5 /dice"). Saving the box would make it a command step.
local function readsAsCommand(text)
  local row = trim(text)
  row = row:match("^%d+%s+(.-)$") or row
  return row:sub(1, 1) == "/"
end

-- A pack's script with every slash command step taken out: a command runs code in another addon,
-- so only the player's own typing makes one, never a pack from someone else. That covers a text
-- step that would turn into one; a step's text is kept on one row, as a line's is.
local function noCommands(script)
  for _, step in pairs(script) do
    if type(step) == "table" then
      step.command = nil
      if type(step.text) == "string" then
        step.text = plain(step.text)
        if readsAsCommand(step.text) then step.text = nil end
      end
    end
  end
  return script
end

-- A scene or moment of the pack, as a saved record with the pack's checks applied, or nil.
local function cleanScene(raw)
  if type(raw) ~= "table" then return nil end
  local scene = {
    name = str(raw.name), channel = raw.channel, emote = str(raw.emote), cooldown = raw.cooldown,
    enabled = raw.enabled, tags = cleanTags(raw.tags), script = noCommands(copyPlain(raw.script, 1)), lines = cleanLines(raw.lines),
    echoGesture = raw.echoGesture,
  }
  if scene.emote == "" then scene.emote = nil end
  -- An icon is a texture path or a file id; the RP Currently text is cleaned as a line is, as it
  -- goes to the player's roleplay profile.
  if ns.Schema.isIcon(raw.icon) then scene.icon = raw.icon end
  scene.currently = cleanWord(raw.currently)
  scene = ns.Schema.cleanScene(scene)
  for i, line in ipairs(scene.lines) do
    if line.enabled == nil then line.enabled = true end
    scene.lines[i] = line
  end
  return scene
end

local function cleanMoment(raw)
  if type(raw) ~= "table" or type(raw.type) ~= "string" then return nil end
  local moment = ns.Schema.cleanMoment({
    type = raw.type, chance = raw.chance, cooldown = raw.cooldown, enabled = raw.enabled,
    icOnly = raw.icOnly, pinned = raw.pinned, priority = raw.priority, filters = copyPlain(raw.filters, 1),
  })
  moment.scene = str(raw.scene)
  return moment
end

-- A name that is safe to keep: no control characters, not empty, not a command word, unique in the pack.
-- Every name stays within MAX_NAME bytes, as the window and the saved data keep it: the name is
-- cut, not the word or number added to it.
local function cleanName(raw, names)
  local name = cleanText(raw)
  if name == "" then name = "Scene" end
  if ns.Store.isReservedName(name) then name = trim(ns.Schema.cut("Scene " .. name, MAX_NAME)) end
  local function numbered(n)
    local suffix = " " .. n
    return trim(ns.Schema.cut(name, MAX_NAME - #suffix)) .. suffix
  end
  local final = name
  if names.taken[final:lower()] then
    local n = names.nextNumber[final:lower()] or 2
    while names.taken[numbered(n):lower()] do n = n + 1 end
    names.nextNumber[final:lower()] = n + 1
    final = numbered(n)
  end
  names.taken[final:lower()] = true
  return final
end

local function cleanWheel(raw, finalNames)
  local pages = {}
  if type(raw) ~= "table" or type(raw.pages) ~= "table" then return { pages = pages } end
  for p, page in ipairs(raw.pages) do
    if p > MAX_WHEEL_PAGES then break end
    pages[p] = {}
    for s = 1, WHEEL_SLOTS do
      local slot = type(page) == "table" and page[s] or false
      local clean = false
      if type(slot) == "table" then
        local renamed = slot.kind == "scene" and finalNames[nameKey(slot.scene)]
        if renamed then clean = { kind = "scene", scene = renamed }
        elseif slot.kind == "emote" and ns.Schema.isToken(slot.token) then
          clean = { kind = "emote", token = slot.token }
        end
      end
      if clean and ns.Schema.isIcon(slot.icon) then clean.icon = slot.icon end
      pages[p][s] = clean
    end
  end
  local names = {}
  for p = 1, #pages do
    local name = type(raw.names) == "table" and cleanWord(raw.names[p], ns.Schema.MAX_PAGE_NAME)
    names[p] = name or false
  end
  return { pages = pages, names = names }
end

-- Size caps: a pack bigger than any real voice is refused whole, not cut. Returns the message to
-- refuse it with, or nil when it fits.
local function oversized(raw)
  if #raw.scenes > MAX_SCENES then return L("PACK_TOO_MANY") end
  for _, item in ipairs(raw.scenes) do
    if type(item) == "table" and type(item.lines) == "table" and #item.lines > MAX_LINES then return L("PACK_TOO_MANY") end
  end
  if type(raw.moments) == "table" then
    if #raw.moments > MAX_MOMENTS then return L("PACK_TOO_MANY") end
    for _, item in ipairs(raw.moments) do
      if type(item) == "table" and type(item.type) == "string" and #item.type > MAX_TYPE then return L("PACK_DAMAGED") end
    end
  end
  return nil
end

local function cleanStrength(raw)
  local n = tonumber(raw)
  return n and math.max(0, math.min(100, math.floor(n))) or 100
end

-- The pack's voice settings, checked, with empty lists for its scenes and moments to come.
local function packData(raw)
  return {
    kind = raw.kind, name = cleanText(raw.name),
    fallbackTarget = cleanWord(raw.fallbackTarget, ns.Schema.MAX_WORD),
    neutralHonorific = cleanWord(raw.neutralHonorific, ns.Schema.MAX_WORD),
    dialect = (type(raw.dialect) == "string" and ns.Dialect.known(raw.dialect)) and raw.dialect or "none",
    dialectCustom = cleanCustom(raw.dialectCustom), dialectCustomName = cleanWord(raw.dialectCustomName, MAX_CUSTOM_NAME) or "",
    dialectAccept = raw.dialectAccept == true, dialectLive = raw.dialectLive == true,
    dialectWords = (ns.Schema.cleanRules(raw.dialectWords, RULE_FROM_BYTES, RULE_TO_BYTES)),
    dialectSounds = (ns.Schema.cleanRules(raw.dialectSounds, RULE_FROM_BYTES, RULE_TO_BYTES)),
    dialectStrength = cleanStrength(raw.dialectStrength),
    dialectChannels = type(raw.dialectChannels) == "table" and ns.Schema.cleanDialectChannels(raw.dialectChannels) or nil,
    speechDrunk = raw.speechDrunk == true, speechHurt = raw.speechHurt == true,
    manner = (raw.manner == "stutter" or raw.manner == "lisp" or raw.manner == "hiss" or raw.manner == "growl") and raw.manner or "none",
    mannerLevel = (type(raw.mannerLevel) == "number") and math.max(0, math.min(3, math.floor(raw.mannerLevel))) or 0,
    keepWords = ns.Schema.cleanWordList(raw.keepWords, ns.Schema.MAX_KEEP_WORDS, ns.Schema.MAX_WORD),
    tongueOn = raw.tongueOn == true,
    -- Brackets would break the "[name] " tag other players parse, so they are stripped as in
    -- Schema.repairVoice and Store.updateVoice.
    tongueName = trim((cleanWord(raw.tongueName, MAX_CUSTOM_NAME) or ""):gsub("[%[%]]", "")),
    tongueWords = ns.Schema.cleanWordList(raw.tongueWords, ns.Schema.MAX_TONGUE_WORDS, ns.Schema.MAX_TONGUE_WORD),
    tongueRules = (ns.Schema.cleanRules(raw.tongueRules, RULE_FROM_BYTES, RULE_TO_BYTES)),
    personality = (ns.Personality and ns.Personality.known(raw.personality)) and raw.personality or "none",
    personalityFromProfile = raw.personalityFromProfile == true,
    scenes = {}, moments = {},
  }
end

-- Checks a pack's text and says what applying it would do, without changing anything.
-- plan.data is the checked pack that Pack.apply needs.
function Pack.plan(text)
  local raw, err = Pack.decode(text)
  if not raw then return nil, err end
  local damaged = L("PACK_DAMAGED")
  if (raw.kind ~= "scene" and raw.kind ~= "voice") or type(raw.scenes) ~= "table" then return nil, damaged end
  local refusal = oversized(raw)
  if refusal then return nil, refusal end

  local data = packData(raw)
  local existing = {}
  for _, scene in ipairs(ns.Store.voice().scenes) do existing[scene.name:lower()] = true end
  local names, finalNames = { taken = {}, nextNumber = {} }, {}   -- finalNames: the pack's name -> the name it was given
  local plan = { kind = raw.kind, scenes = {}, moments = 0, replies = 0, data = data }
  local listeners = {}
  for _, item in ipairs(raw.scenes) do
    local scene = cleanScene(item)
    if scene then
      local key = nameKey(item.name)
      scene.name = cleanName(item.name, names)
      if key ~= "" and not finalNames[key] then finalNames[key] = scene.name end
      data.scenes[#data.scenes + 1] = scene
      if raw.kind == "voice" and type(item.replies) == "table" then listeners[scene] = item.replies end
      plan.scenes[#plan.scenes + 1] = { name = scene.name, clash = existing[scene.name:lower()] == true }
    end
  end
  if raw.kind == "scene" and #data.scenes == 0 then return nil, damaged end

  for scene, rules in pairs(listeners) do
    for i, rule in ipairs(rules) do
      if i > ns.Schema.MAX_REPLIES then break end
      if type(rule) == "table" then
        local match = cleanWord(rule.match, ns.Schema.MAX_REPLY_MATCH)
        local target = finalNames[nameKey(rule.scene)]
        if match and target and (rule.afterScene == nil or type(rule.afterScene) == "boolean") then
          scene.replies = scene.replies or {}
          scene.replies[#scene.replies + 1] = { match = match, scene = target, afterScene = rule.afterScene or nil }
          plan.replies = plan.replies + 1
        end
      end
    end
  end

  if type(raw.moments) == "table" then
    for _, item in ipairs(raw.moments) do
      local moment = cleanMoment(item)
      if moment then
        moment.scene = moment.scene and finalNames[nameKey(moment.scene)] or nil
        data.moments[#data.moments + 1] = moment
      end
    end
  end
  plan.moments = #data.moments
  if raw.kind == "voice" then data.wheel = cleanWheel(raw.wheel, finalNames) end
  return plan
end

-- mode: "newVoice", "merge" or "replace". Returns true, or false and a message.
function Pack.apply(plan, mode, includeReplies)
  if type(plan) ~= "table" or type(plan.data) ~= "table" then return false, L("PACK_DAMAGED") end
  if not ns.Store.importPack(plan.data, mode, includeReplies) then return false, L("PACK_DAMAGED") end
  return true
end

ns.Pack = Pack
