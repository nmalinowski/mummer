local _, ns = ...

local Bus = {}
local subscribers = {}

function Bus.on(topic, fn)
  local list = subscribers[topic]
  if not list then list = {}; subscribers[topic] = list end
  list[#list + 1] = ns.Guard.wrap(fn, "Bus:" .. tostring(topic))
end

function Bus.emit(topic, ...)
  local list = subscribers[topic]
  if not list then return end
  for i = 1, #list do list[i](...) end
end

ns.Bus = Bus
