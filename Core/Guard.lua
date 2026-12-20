local _, ns = ...

-- Error guard: every handler the addon gives the game (events, timers, hooks, bindings) is wrapped so
-- an error is printed, at most once every REPORT_INTERVAL seconds per message, instead of breaking the
-- caller. Lua 5.1 only.
local REPORT_INTERVAL = 10

local Guard = {}
local lastReported = {}

local function report(label, message)
  message = tostring(message)
  local now = GetTime()
  local key = tostring(label) .. "\n" .. message
  local last = lastReported[key]
  if last and now - last < REPORT_INTERVAL then return end
  lastReported[key] = now
  print(ns.L("ERROR", tostring(label), message))
end

local function finish(label, ok, ...)
  if ok then return ... end
  report(label, (...))
  return nil
end

-- Wrap fn so an error is reported (throttled) instead of thrown; returns nil on error.
-- The call allocates nothing: pcall takes the arguments as they are and one shared finish reads the result.
function Guard.wrap(fn, label)
  return function(...) return finish(label, pcall(fn, ...)) end
end

ns.Guard = Guard
