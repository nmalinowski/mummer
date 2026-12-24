local _, ns = ...

-- A short code for one custom dialect (!MUMD1:) or one tongue (!MUMT1:). The last four hex digits
-- are a checksum. A code that was edited in the middle is refused. This is not a voice pack.
-- Lua 5.1 only.
local Share = {}

local ALPHA = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
local INDEX = {}
for i = 1, #ALPHA do INDEX[ALPHA:sub(i, i)] = i - 1 end

local MAX_BODY = 8000
-- The longest code a body of MAX_BODY can make: 4 chars per 3 bytes, plus "!MUMD1:" and ":xxxx".
-- Anything longer is refused before it is decoded.
local MAX_CODE = 11000

local function encode(data)
  local out, i = {}, 1
  while i <= #data do
    local a, b, c = data:byte(i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local c1 = math.floor(n / 262144) % 64
    local c2 = math.floor(n / 4096) % 64
    local c3 = math.floor(n / 64) % 64
    local c4 = n % 64
    out[#out + 1] = ALPHA:sub(c1 + 1, c1 + 1) .. ALPHA:sub(c2 + 1, c2 + 1)
    if b then out[#out + 1] = ALPHA:sub(c3 + 1, c3 + 1) end
    if c then out[#out + 1] = ALPHA:sub(c4 + 1, c4 + 1) end
    i = i + 3
  end
  return table.concat(out)
end

local function decode(data)
  if type(data) ~= "string" or data == "" or data:find("[^" .. ALPHA:gsub("%-", "%%-") .. "]") then return nil end
  local bytes, i = {}, 1
  while i <= #data do
    local remain = #data - i + 1
    if remain < 2 then return nil end
    local take = remain >= 4 and 4 or remain
    local c1 = INDEX[data:sub(i, i)]
    local c2 = INDEX[data:sub(i + 1, i + 1)]
    local c3 = take >= 3 and INDEX[data:sub(i + 2, i + 2)] or nil
    local c4 = take >= 4 and INDEX[data:sub(i + 3, i + 3)] or nil
    if not c1 or not c2 or (take >= 3 and not c3) or (take >= 4 and not c4) then return nil end
    local n = c1 * 262144 + c2 * 4096 + (c3 or 0) * 64 + (c4 or 0)
    bytes[#bytes + 1] = string.char(math.floor(n / 65536) % 256)
    if take >= 3 then bytes[#bytes + 1] = string.char(math.floor(n / 256) % 256) end
    if take >= 4 then bytes[#bytes + 1] = string.char(n % 256) end
    i = i + take
  end
  return table.concat(bytes)
end

local function checksum(payload)
  local h = 0
  for i = 1, #payload do h = (h * 33 + payload:byte(i)) % 65536 end
  return string.format("%04x", h)
end

local function plain(s)
  if type(s) ~= "string" then return "" end
  return (s:gsub("[\r\n\t]", " "))
end

local function seal(kind, body)
  if type(body) ~= "string" or #body > MAX_BODY then return nil end
  local b64 = encode(body)
  return "!" .. kind .. ":" .. b64 .. ":" .. checksum(b64)
end

local function open(kind, text)
  if type(text) ~= "string" or #text > MAX_CODE then return nil end
  text = text:gsub("%s", "")
  local b64, sum = text:match("^!" .. kind .. ":([A-Za-z0-9_%-]+):(%x%x%x%x)$")
  if not b64 or sum ~= checksum(b64) then return nil end
  return decode(b64)
end

function Share.dialectCode(voice)
  if type(voice) ~= "table" then return nil end
  local lines = { "N" .. plain(voice.dialectCustomName) }
  for _, rule in ipairs(voice.dialectWords or {}) do
    if type(rule) == "table" and type(rule.from) == "string" and rule.from ~= ""
        and type(rule.to) == "string" and rule.to ~= "" then
      lines[#lines + 1] = "W" .. plain(rule.from) .. "\t" .. plain(rule.to)
    end
  end
  for _, rule in ipairs(voice.dialectSounds or {}) do
    if type(rule) == "table" and type(rule.from) == "string" and rule.from ~= ""
        and type(rule.to) == "string" and rule.to ~= "" then
      lines[#lines + 1] = "S" .. plain(rule.from) .. "\t" .. plain(rule.to)
    end
  end
  return seal("MUMD1", table.concat(lines, "\n"))
end

function Share.readDialect(text)
  local body = open("MUMD1", text)
  if not body then return nil end
  local name, words, sounds = "", {}, {}
  for line in (body .. "\n"):gmatch("(.-)\n") do
    local kind, rest = line:sub(1, 1), line:sub(2)
    if kind == "N" then name = rest
    elseif kind == "W" or kind == "S" then
      local from, to = rest:match("^(.-)\t(.*)$")
      if from and from ~= "" and to and to ~= "" then
        local list = kind == "W" and words or sounds
        if #list < 1000 then list[#list + 1] = { from = from, to = to } end
      end
    end
  end
  return { name = name, words = words, sounds = sounds }
end

function Share.isDialect(text)
  return type(text) == "string" and text:find("!MUMD1:", 1, true) ~= nil
end

-- Rules travel as R lines (from, a tab, to), which older readers skip: a code with rules imports
-- on an older Mummer as its name and words alone, and a rules-only code is refused there.
function Share.tongueCode(name, words, rules)
  local lines = { "N" .. plain(name) }
  for _, word in ipairs(words or {}) do
    if type(word) == "string" and word ~= "" then lines[#lines + 1] = "W" .. plain(word) end
  end
  for _, rule in ipairs(rules or {}) do
    if type(rule) == "table" and type(rule.from) == "string" and rule.from ~= ""
        and type(rule.to) == "string" and rule.to ~= "" then
      lines[#lines + 1] = "R" .. plain(rule.from) .. "\t" .. plain(rule.to)
    end
  end
  if lines[1] == "N" or #lines == 1 then return nil, ns.L.TONGUE_SHARE_INCOMPLETE end
  local code = seal("MUMT1", table.concat(lines, "\n"))
  if not code then return nil, ns.L.SHARE_TOO_BIG end
  return code
end

function Share.readTongue(text)
  local body = open("MUMT1", text)
  if not body then return nil end
  local name, words, rules = "", {}, {}
  for line in (body .. "\n"):gmatch("(.-)\n") do
    local kind, rest = line:sub(1, 1), line:sub(2)
    if kind == "N" then name = rest
    elseif kind == "W" and rest ~= "" and #words < 500 then words[#words + 1] = rest
    elseif kind == "R" then
      local from, to = rest:match("^(.-)\t(.*)$")
      if from and from ~= "" and to and to ~= "" and #rules < 1000 then
        rules[#rules + 1] = { from = from, to = to }
      end
    end
  end
  if name == "" or (#words == 0 and #rules == 0) then return nil end
  return { name = name, words = words, rules = rules }
end

function Share.isTongue(text)
  return type(text) == "string" and text:find("!MUMT1:", 1, true) ~= nil
end

ns.ShareCode = Share
