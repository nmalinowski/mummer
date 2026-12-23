local _, ns = ...

-- Split a line into chat messages of at most `limit` bytes. The cut falls on a space. A link, a
-- color code, a parenthesis span, or an *asterisk* span stays in one piece. Nothing here waits on
-- a timer: the caller sends every piece inside the same key press. Lua 5.1 only.
local Split = {}

local function pack(atoms, limit)
  local chunks, buf, size = {}, {}, 0
  local function flush()
    if #buf == 0 then return end
    local text = table.concat(buf):gsub("^%s+", ""):gsub("%s+$", "")
    buf, size = {}, 0
    if text ~= "" then chunks[#chunks + 1] = text end
  end
  for _, atom in ipairs(atoms) do
    local piece = atom
    local n = #piece
    if piece:find("^%s+$") then
      if size > 0 and size + n <= limit then
        buf[#buf + 1] = piece
        size = size + n
      end
    elseif n > limit then
      flush()
      local fitted = ns.Dialect and ns.Dialect.fit(piece, limit) or piece:sub(1, limit)
      if type(fitted) == "string" and fitted ~= "" then chunks[#chunks + 1] = fitted end
    elseif size > 0 and size + n > limit then
      flush()
      buf[1] = piece
      size = n
    else
      buf[#buf + 1] = piece
      size = size + n
    end
  end
  flush()
  return chunks
end

-- Restored pieces of a shielded line: a protected span is one piece, and the rest is split into
-- words and the spaces between them.
local function atoms(shielded, kept)
  local out, pos = {}, 1
  while pos <= #shielded do
    local a, b, digits = shielded:find("\1([\16-\31]+)\2", pos)
    if a == pos then
      -- A chat link is several shields in a row (color, the link, |r). They stay one piece.
      local piece = ns.Dialect.restored("\1" .. digits .. "\2", kept)
      pos = b + 1
      while true do
        local a2, b2, digits2 = shielded:find("\1([\16-\31]+)\2", pos)
        if a2 ~= pos then break end
        piece = piece .. ns.Dialect.restored("\1" .. digits2 .. "\2", kept)
        pos = b2 + 1
      end
      out[#out + 1] = piece
    else
      local stop = (a or (#shielded + 1)) - 1
      local plain = shielded:sub(pos, stop)
      local at = 1
      while at <= #plain do
        local s, e = plain:find("%s+", at)
        if s == at then
          out[#out + 1] = plain:sub(s, e)
          at = e + 1
        else
          local wend = s and (s - 1) or #plain
          out[#out + 1] = plain:sub(at, wend)
          at = wend + 1
        end
      end
      pos = stop + 1
    end
  end
  return out
end

function Split.chunks(text, limit)
  limit = limit or 255
  if type(text) ~= "string" or text == "" then return {} end
  if #text <= limit then return { text } end
  if not (ns.Dialect and ns.Dialect.shielded) then return pack({ text }, limit) end
  local shielded, kept = ns.Dialect.shielded(text)
  local pieces = atoms(shielded, kept)
  if #pieces == 0 then return { text } end
  return pack(pieces, limit)
end

ns.Split = Split
