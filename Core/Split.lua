local _, ns = ...

-- Split a line into chat messages of at most `limit` bytes. The cut falls on a space. A link, a
-- color code, a parenthesis span, or an *asterisk* span stays in one piece. Nothing here waits on
-- a timer: the caller sends every piece inside the same key press. Lua 5.1 only.
local Split = {}

-- Token bytes are never whitespace, so words containing a shield (including a colored link)
-- can be restored after the whitespace scan without splitting the shield itself.
function Split.atoms(text)
  local shielded, kept = ns.Dialect.shielded(text)
  local out, pos = {}, 1
  while pos <= #shielded do
    local _, stop = shielded:find("^%s+", pos)
    if not stop then _, stop = shielded:find("^%S+", pos) end
    out[#out + 1] = ns.Dialect.restored(shielded:sub(pos, stop), kept)
    pos = stop + 1
  end
  return out
end

function Split.chunks(text, limit)
  limit = limit or 255
  if type(text) ~= "string" or text == "" or limit < 1 then return {} end
  if #text <= limit then return { text } end
  local chunks, line, space = {}, "", ""
  local function flush()
    if line ~= "" then chunks[#chunks + 1] = line end
    line, space = "", ""
  end
  for _, atom in ipairs(Split.atoms(text)) do
    if atom:find("^%s") then
      space = atom
    else
      if #line + #space + #atom > limit then flush() end
      -- An atom larger than a whole message must give up its formatting, not its tail.
      if #atom > limit then atom = ns.Schema.stripEscapes(atom, "double") end
      while #atom > limit do
        local head = ns.Variables.fit(atom, limit)
        if head == "" then return {} end
        chunks[#chunks + 1] = head
        atom = atom:sub(#head + 1)
      end
      line = line .. (line ~= "" and space or "") .. atom
      space = ""
    end
  end
  flush()
  return chunks
end

ns.Split = Split
