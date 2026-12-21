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

-- Parse the text format. Returns the play and notes { cut = n, split = n, dropped = n } (rows
-- over the limits, long speeches split into lines, rows that could not be kept).
function Play.parse(text)
  local play, notes = { roles = {}, rows = {} }, { cut = 0, split = 0, dropped = 0 }
  local index, last = {}, nil   -- last: the role index and channel of the row before, for a speech that goes on
  local function add(row)
    if #play.rows >= MAX_ROWS then notes.dropped = notes.dropped + 1 return end
    play.rows[#play.rows + 1] = row
  end
  for raw in (tostring(text or "") .. "\n"):gmatch("(.-)\r?\n") do
    local row = plain(raw)
    if row ~= "" then
      local heading = row:match("^#+%s*(.-)$")
      local direction = row:match("^%[(.-)%]$") or row:match("^%((.-)%)$")
      if heading then
        if heading ~= "" then add({ k = "h", t = cut(heading, MAX_TEXT) }) end
        last = nil
      elseif direction then
        direction = trim(direction)
        if direction ~= "" then add({ k = "d", t = cut(direction, MAX_TEXT) }) end
      else
        local who, said = row:match("^([^:]+):%s*(.*)$")
        local name = who and roleName(who)
        if name and not index[name:lower()] then name = newRoleName(name) end
        local role, channel
        if name then
          role = roleIndex(play, index, name)
          if not role then notes.dropped = notes.dropped + 1 end
          channel, said = channelOf(trim(said))
        elseif last then
          role = last.role
          channel, said = channelOf(row)
          if channel == "SAY" and last.channel ~= "SAY" and not row:find("^/") then channel = last.channel end
        else
          -- Words with nobody to say them yet read as a direction.
          add({ k = "d", t = cut(row, MAX_TEXT) })
        end
        if role and said ~= "" then
          local pieces = split(said, SPLIT_AT)
          if #pieces > 1 then notes.split = notes.split + 1 end
          for _, piece in ipairs(pieces) do add({ k = "l", r = role, c = channel, t = piece }) end
          last = { role = role, channel = channel }
        elseif role then
          last = { role = role, channel = channel }
        end
      end
    end
  end
  return play, notes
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
function Play.clean(raw)
  if type(raw) ~= "table" or type(raw.roles) ~= "table" or type(raw.rows) ~= "table" then return nil end
  local play = { roles = {}, rows = {} }
  local map, seen = {}, {}
  for i, name in ipairs(raw.roles) do
    if i > MAX_ROLES then break end
    local clean = isString(name) and roleName(plain(name)) or nil
    if clean and not seen[clean:lower()] then
      play.roles[#play.roles + 1] = clean
      seen[clean:lower()] = #play.roles
      map[i] = #play.roles
    elseif clean then
      map[i] = seen[clean:lower()]
    end
  end
  for _, row in ipairs(raw.rows) do
    if #play.rows >= MAX_ROWS then break end
    if type(row) == "table" and KINDS[row.k] and isString(row.t) then
      local text = cut(plain(row.t), MAX_TEXT)
      if text ~= "" then
        if row.k == "l" then
          local role = type(row.r) == "number" and map[row.r] or nil
          if role then
            play.rows[#play.rows + 1] = { k = "l", r = role, c = CHANNELS[row.c] and row.c or "SAY", t = text }
          end
        else
          play.rows[#play.rows + 1] = { k = row.k, t = text }
        end
      end
    end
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

ns.Play = Play
