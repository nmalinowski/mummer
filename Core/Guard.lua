local _, ns = ...

local unpack = unpack or table.unpack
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

-- Wrap fn so an error is reported (throttled) instead of thrown; returns nil on error.
function Guard.wrap(fn, label)
  return function(...)
    local args = { n = select("#", ...), ... }
    local function finish(ok, ...)
      if ok then return ... end
      report(label, (...))
      return nil
    end
    return finish(xpcall(function() return fn(unpack(args, 1, args.n)) end, tostring))
  end
end

ns.Guard = Guard
