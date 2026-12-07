local _, ns = ...

-- Missing keys return the key itself; calling L("KEY", ...) formats it.
local L = setmetatable({}, {
  __index = function(_, key) return key end,
  __call = function(t, key, ...)
    local text = rawget(t, key) or key
    if select("#", ...) > 0 then return string.format(text, ...) end
    return text
  end,
})

L.ERROR = "In Character: error in %s: %s"

ns.L = L
