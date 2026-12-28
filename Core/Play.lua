local _, ns = ...

-- Plays: a script for several players, each line said by one role. The text format, one row each:
--   ROMEO: But soft, what light through yonder window breaks?   a line Romeo says
--   It is the east, and Juliet is the sun.                       the same speaker goes on
--   JULIET: /e leans on the balcony.                             an emote (/y yells, /s says)
--   [Enter the Nurse]  or  (Aside)                               a stage direction, never said
--   # Act 2, Scene 2                                             a heading: where a scene starts
-- A play is { roles = { "Romeo", ... }, rows = { row, ... } }; a row is { k = "l", r = role index,
-- c = "SAY" | "EMOTE" | "YELL", t = text } for a line, { k = "d", t = text } for a direction and
-- { k = "h", t = text } for a heading. The short keys keep a play small when it is sent to other
-- players. Plays come from other players too, so clean() takes anything and returns a play or nil.
-- Pure data: no game APIs. Lua 5.1 only.
local Play = {}

local MAX_ROWS = 500
local MAX_ROLES = 40
local MAX_ROLE = 32       -- bytes in a role's name
local MAX_TEXT = 255      -- bytes in one row: one chat message
local SPLIT_AT = 250      -- a longer speech is split into lines of at most this many bytes
local MAX_NAME = 64       -- bytes in a play's name
Play.MAX_ROWS, Play.MAX_ROLES, Play.MAX_ROLE, Play.MAX_NAME = MAX_ROWS, MAX_ROLES, MAX_ROLE, MAX_NAME

local CHANNELS = { SAY = true, EMOTE = true, YELL = true }
local MARKS = { s = "SAY", say = "SAY", e = "EMOTE", em = "EMOTE", me = "EMOTE", emote = "EMOTE", y = "YELL", yell = "YELL" }
local KINDS = { l = true, d = true, h = true }

local function trim(s) return ns.Schema.trim(s) end
local function cut(s, n) return ns.Schema.cut(s, n) end

-- A row's text as kept: one line, no control characters or escape codes, trimmed.
local function plain(text)
  text = ns.Schema.stripEscapes(tostring(text or ""), "drop")
  return trim((text:gsub("%c", " ")))
end

-- Split text into pieces of at most maxBytes, at spaces where it can, never inside a character.
local function split(text, maxBytes)
  local pieces = {}
  while #text > maxBytes do
    local piece = cut(text, maxBytes)
    local space = piece:match("^.*()%s")
    if space and space > maxBytes / 2 then piece = piece:sub(1, space - 1) end
    pieces[#pieces + 1] = trim(piece)
    text = trim(text:sub(#piece + 1))
  end
  if text ~= "" then pieces[#pieces + 1] = text end
  return pieces
end

-- A role name: short, starting with a letter (or a non-ASCII byte, for names in other
-- alphabets), with no bracket, slash or sentence mark in it.
local function roleName(word)
  word = trim(word)
  if word == "" or #word > MAX_ROLE then return nil end
  if not word:find("^[%a\128-\255]") then return nil end
  if word:find("[%[%]%(%)/{}<>|#:,;!?\"]") then return nil end
  return word
end

local MAX_ROLE_WORDS = 3

-- Whether the words in front of a colon name a new role: at most three words, each starting with a
-- capital letter or a non-ASCII byte ("ROMEO", "Lady Capulet", "First Citizen"). A verse that has a
-- colon in it ("Deny thy father: and refuse thy name") is then the speech going on, not a new role.
local function newRoleName(word)
  local name = roleName(word)
  if not name then return nil end
  local count = 0
  for part in name:gmatch("%S+") do
    count = count + 1
    if count > MAX_ROLE_WORDS or not part:find("^[%u\128-\255]") then return nil end
  end
  return name
end

-- The play's roles, found or added by name (case does not matter); nil when there are already
-- MAX_ROLES.
local function roleIndex(play, index, name)
  local key = name:lower()
  if index[key] then return index[key] end
  if #play.roles >= MAX_ROLES then return nil end
  play.roles[#play.roles + 1] = name
  index[key] = #play.roles
  return #play.roles
end

-- What a line's text says it is: "/e kneels." is an emote, "/y Run!" a yell; else said.
local function channelOf(text)
  local mark, rest = text:match("^/(%a+)%s+(.+)$")
  if mark and MARKS[mark:lower()] then return MARKS[mark:lower()], trim(rest) end
  return "SAY", text
end

-- A parse in progress: the play so far, its notes, the roles by lower-case name, and the speaker of
-- the row before (role and channel), whom a row with no name goes on with.
local function newParse()
  return { play = { roles = {}, rows = {} }, notes = { split = 0, dropped = 0 }, index = {}, last = nil }
end

local function add(p, row)
  if #p.play.rows >= MAX_ROWS then p.notes.dropped = p.notes.dropped + 1 return end
  p.play.rows[#p.play.rows + 1] = row
end

-- A speech, split into lines that fit one chat message.
local function addSpeech(p, role, channel, said)
  p.last = { role = role, channel = channel }
  if said == "" then return end
  local pieces = split(said, SPLIT_AT)
  if #pieces > 1 then p.notes.split = p.notes.split + 1 end
  for _, piece in ipairs(pieces) do add(p, { k = "l", r = role, c = channel, t = piece }) end
end

-- "ROLE: words": a known role, or a new one with a name that reads as one.
local function namedSpeech(p, row)
  local who, said = row:match("^([^:]+):%s*(.*)$")
  local name = who and roleName(who)
  if name and not p.index[name:lower()] then name = newRoleName(name) end
  if not name then return false end
  local role = roleIndex(p.play, p.index, name)
  if not role then p.notes.dropped = p.notes.dropped + 1 return true end
  addSpeech(p, role, channelOf(trim(said)))
  return true
end

-- A row with no name: the speaker before goes on, in the same channel unless the row marks its own.
-- With nobody speaking yet, the words read as a direction.
local function goingOn(p, row)
  if not p.last then add(p, { k = "d", t = cut(row, MAX_TEXT) }) return end
  local channel, said = channelOf(row)
  if channel == "SAY" and not row:find("^/") then channel = p.last.channel end
  addSpeech(p, p.last.role, channel, said)
end

local function readRow(p, row)
  local heading = row:match("^#+%s*(.-)$")
  if heading then
    if heading ~= "" then add(p, { k = "h", t = cut(heading, MAX_TEXT) }) end
    p.last = nil
    return
  end
  local direction = row:match("^%[(.-)%]$") or row:match("^%((.-)%)$")
  if direction then
    direction = trim(direction)
    if direction ~= "" then add(p, { k = "d", t = cut(direction, MAX_TEXT) }) end
    return
  end
  if not namedSpeech(p, row) then goingOn(p, row) end
end

-- Parse the text format. Returns the play and notes { split = n, dropped = n }: long speeches split
-- into lines, and rows over the limits left out.
function Play.parse(text)
  local p = newParse()
  for raw in (tostring(text or "") .. "\n"):gmatch("(.-)\r?\n") do
    local row = plain(raw)
    if row ~= "" then readRow(p, row) end
  end
  return p.play, p.notes
end

local CHANNEL_MARK = { EMOTE = "/e ", YELL = "/y " }

-- The play in the text format, every line with its role in front, so it reads back the same.
function Play.text(play)
  if type(play) ~= "table" or type(play.rows) ~= "table" then return "" end
  local out = {}
  for _, row in ipairs(play.rows) do
    if row.k == "h" then
      if #out > 0 then out[#out + 1] = "" end
      out[#out + 1] = "# " .. row.t
    elseif row.k == "d" then
      out[#out + 1] = "[" .. row.t .. "]"
    elseif row.k == "l" then
      local text = row.t
      -- A said line that starts with a slash would read back as an emote or a yell.
      if row.c == "SAY" and text:find("^/%a+%s") then text = "/s " .. text end
      out[#out + 1] = (play.roles[row.r] or "?") .. ": " .. (CHANNEL_MARK[row.c] or "") .. text
    end
  end
  return table.concat(out, "\n")
end

local function isString(v) return type(v) == "string" end

-- A play from anywhere (saved data, another player) held to the format's shape and limits: every
-- row's text plain and cut, every line's role one of the play's roles. Returns the play, or nil
-- when nothing of it is usable.
-- The roles, plain and unique by name; map[raw index] = kept index (two spellings of one name share).
local function cleanRoles(raw)
  local roles, map, seen = {}, {}, {}
  for i, name in ipairs(raw) do
    if i > MAX_ROLES then break end
    local clean = isString(name) and roleName(plain(name)) or nil
    if clean then
      local key = clean:lower()
      if not seen[key] then
        roles[#roles + 1] = clean
        seen[key] = #roles
      end
      map[i] = seen[key]
    end
  end
  return roles, map
end

-- One row, or nil: a line must name one of the kept roles, and every row must have text left.
local function cleanRow(row, map)
  if type(row) ~= "table" or not KINDS[row.k] or not isString(row.t) then return nil end
  local text = cut(plain(row.t), MAX_TEXT)
  if text == "" then return nil end
  if row.k ~= "l" then return { k = row.k, t = text } end
  local role = type(row.r) == "number" and map[row.r] or nil
  if not role then return nil end
  return { k = "l", r = role, c = CHANNELS[row.c] and row.c or "SAY", t = text }
end

function Play.clean(raw)
  if type(raw) ~= "table" or type(raw.roles) ~= "table" or type(raw.rows) ~= "table" then return nil end
  local roles, map = cleanRoles(raw.roles)
  local play = { roles = roles, rows = {} }
  for _, row in ipairs(raw.rows) do
    if #play.rows >= MAX_ROWS then break end
    play.rows[#play.rows + 1] = cleanRow(row, map)
  end
  if #play.rows == 0 then return nil end
  return play
end

-- A play's name as kept: plain, trimmed and short; "" when there is none.
function Play.cleanName(name)
  return trim(cut(plain(name), MAX_NAME))
end

-- What a play holds: lines, directions, headings and roles, and how many lines each role has.
function Play.summary(play)
  local out = { lines = 0, directions = 0, headings = 0, roles = #(play and play.roles or {}), byRole = {} }
  for _, row in ipairs(play and play.rows or {}) do
    if row.k == "l" then
      out.lines = out.lines + 1
      out.byRole[row.r] = (out.byRole[row.r] or 0) + 1
    elseif row.k == "d" then out.directions = out.directions + 1
    else out.headings = out.headings + 1 end
  end
  return out
end

-- A short fingerprint of a play's roles and rows: two players with the same fingerprint have the
-- same play, so a copy already kept need not be sent again. Arithmetic stays within the integers
-- a Lua number holds exactly.
function Play.fingerprint(play)
  local h1, h2 = 5381, 52711
  local function feed(s)
    for i = 1, #s do
      local b = s:byte(i)
      h1 = (h1 * 33 + b) % 16777213
      h2 = (h2 * 31 + b) % 16777199
    end
  end
  for _, name in ipairs(play.roles) do feed(name); feed("\1") end
  for _, row in ipairs(play.rows) do feed(row.k); feed(tostring(row.r or 0)); feed(row.c or ""); feed(row.t); feed("\2") end
  return string.format("%06x%06x%d", h1, h2, #play.rows)
end

-- A deep copy, so a session's play never changes when the saved one is edited.
function Play.copy(play)
  local out = { roles = {}, rows = {} }
  for i, name in ipairs(play.roles) do out.roles[i] = name end
  for i, row in ipairs(play.rows) do out.rows[i] = { k = row.k, r = row.r, c = row.c, t = row.t } end
  return out
end

-- The index of the heading at or before row i (where the current scene began), or nil.
function Play.headingBefore(play, i)
  for j = math.min(i, #play.rows), 1, -1 do
    if play.rows[j].k == "h" then return j end
  end
  return nil
end

-- The headings: { { index, text }, ... }, for jumping to a scene.
function Play.headings(play)
  local out = {}
  for i, row in ipairs(play.rows) do
    if row.k == "h" then out[#out + 1] = { index = i, text = row.t } end
  end
  return out
end

-- Branches stay ordinary direction rows in saved and shared scripts. One destination is
-- automatic, two to four await the director. Forward destinations rule out automatic loops.
function Play.branches(play)
  local headings, routes = {}, {}
  for _, heading in ipairs(Play.headings(play)) do
    local key = heading.text:lower()
    headings[key] = headings[key] and 0 or heading.index
  end
  for i, row in ipairs(play.rows) do
    if row.k == "d" then
      local verb, args = row.t:match("^@(%a+)%s*(.*)$")
      if verb == "end" then
        if args ~= "" then return nil, i end
        routes[i] = { #play.rows + 1 }
      elseif verb == "choose" or verb == "go" then
        local targets, seen = {}, {}
        for name in (args .. "/"):gmatch("([^/]*)/") do
          local at = headings[trim(name):lower()]
          if not at or at <= i or seen[at] then return nil, i end
          targets[#targets + 1], seen[at] = at, true
        end
        if verb == "go" and #targets ~= 1 or verb == "choose" and (#targets < 2 or #targets > 4) then
          return nil, i
        end
        routes[i] = targets
      end
    end
  end
  return routes
end

ns.Play = Play
