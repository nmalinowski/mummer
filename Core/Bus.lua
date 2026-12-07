local _, ns = ...

local Bus = {}
local subscribers = {}

function Bus.on(topic, fn)
  local list = subscribers[topic]
  if not list then list = {}; subscribers[topic] = list end
  list[#list + 1] = ns.Guard.wrap(fn, "Bus:" .. tostring(topic))
end

-- Returns how many subscribers were called, so a caller can tell nobody was listening.
function Bus.emit(topic, ...)
  local list = subscribers[topic]
  if not list then return 0 end
  for i = 1, #list do list[i](...) end
  return #list
end

ns.Bus = Bus
