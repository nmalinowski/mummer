local function setup(texts)
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  -- A small deterministic generator (LCG) so the shuffles repeat run to run.
  local seed = 12345
  ns.random = function(n)
    seed = (seed * 1103515245 + 12345) % 2147483648
    return (math.floor(seed / 65536) % n) + 1
  end
  local scene = ns.Store.addScene("Test")
  for _, text in ipairs(texts or {}) do ns.Store.addLine(scene.id, text) end
  return ns, ns.Store, ns.Rotation, ns.Store.scene(scene.id)
end

test("no enabled lines gives nil", function()
  local _, Store, Rotation, scene = setup({ "a", "b" })
  for _, line in ipairs(scene.lines) do Store.updateLine(scene.id, line.id, { enabled = false }) end
  eq(Rotation.next(scene), nil); eq(Rotation.peek(scene), nil)
  local _, _, R2, empty = setup({})
  eq(R2.next(empty), nil)
end)

test("one line is returned every time", function()
  local _, _, Rotation, scene = setup({ "only" })
  for _ = 1, 5 do eq(Rotation.next(scene).text, "only") end
end)

test("two lines alternate strictly", function()
  local _, _, Rotation, scene = setup({ "a", "b" })
  local previous
  for i = 1, 20 do
    local line = Rotation.next(scene)
    if previous then truthy(line.id ~= previous, "repeat on draw " .. i) end
    previous = line.id
  end
end)

test("five lines never repeat running and each refill window holds all five", function()
  local _, _, Rotation, scene = setup({ "a", "b", "c", "d", "e" })
  local previous, window = nil, {}
  for i = 1, 500 do
    local line = Rotation.next(scene)
    if previous then truthy(line.id ~= previous, "repeat on draw " .. i) end
    previous = line.id
    window[line.id] = true
    if i % 5 == 0 then
      local n = 0
      for _ in pairs(window) do n = n + 1 end
      eq(n, 5, "window ending at draw " .. i)
      window = {}
    end
  end
end)

test("disabled lines are left out of the bag", function()
  local _, Store, Rotation, scene = setup({ "a", "b", "c" })
  Store.updateLine(scene.id, scene.lines[2].id, { enabled = false })
  for _ = 1, 20 do truthy(Rotation.next(scene).text ~= "b") end
end)

test("peek then next return the same line, and peek does not consume", function()
  local _, _, Rotation, scene = setup({ "a", "b", "c" })
  for _ = 1, 10 do
    local peeked = Rotation.peek(scene)
    eq(Rotation.peek(scene).id, peeked.id)
    eq(Rotation.next(scene).id, peeked.id)
  end
end)

test("editing a line resets the bag", function()
  local ns, Store, Rotation, scene = setup({ "a", "b", "c" })
  Rotation.next(scene)
  Store.updateLine(scene.id, scene.lines[1].id, { text = "changed" })
  local seen = {}
  for _ = 1, 3 do seen[Rotation.next(scene).id] = true end
  local n = 0
  for _ in pairs(seen) do n = n + 1 end
  eq(n, 3, "a full fresh bag of three after the edit")
end)

test("a deleted line is never drawn from a stale bag", function()
  local _, Store, Rotation, scene = setup({ "a", "b", "c" })
  Rotation.peek(scene)
  local gone = scene.lines[1]
  Store.deleteLine(scene.id, gone.id)
  for _ = 1, 10 do truthy(Rotation.next(scene).id ~= gone.id) end
end)

test("changing the scene or the voice drops the bags", function()
  local ns, Store, Rotation, scene = setup({ "a", "b" })
  Rotation.next(scene)
  Store.updateScene(scene.id, { name = "Renamed" })
  eq(Rotation.next(scene) ~= nil, true)
  local home = Store.voice().key
  Store.useVoice(Store.newVoice("Other").key)
  Store.useVoice(home)
  local seen, n = {}, 0
  for _ = 1, 2 do seen[Rotation.next(scene).id] = true end
  for _ in pairs(seen) do n = n + 1 end
  eq(n, 2, "a fresh bag after the voice switch")
end)

test("accept rejecting every line gives nil without looping", function()
  local _, _, Rotation, scene = setup({ "a", "b", "c" })
  local calls = 0
  eq(Rotation.next(scene, function() calls = calls + 1; return false end), nil)
  eq(calls, 3)
end)

test("accept skips a rejected line and returns the next", function()
  local _, _, Rotation, scene = setup({ "a", "b", "c" })
  local rejected = Rotation.peek(scene)
  local line = Rotation.next(scene, function(l) return l.id ~= rejected.id end)
  truthy(line and line.id ~= rejected.id)
end)

test("reset starts a fresh bag", function()
  local _, _, Rotation, scene = setup({ "a", "b", "c" })
  Rotation.next(scene)
  Rotation.reset(scene.id)
  local seen, n = {}, 0
  for _ = 1, 3 do seen[Rotation.next(scene).id] = true end
  for _ in pairs(seen) do n = n + 1 end
  eq(n, 3)
end)
