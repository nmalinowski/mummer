local function setup(texts)
  local ns = fresh()
  ns.Store.load({}, {}, "Aria-Realm")
  -- A small deterministic generator (LCG) so the shuffles repeat run to run.
  local seed = 12345
  ns.random = function(n)
    seed = (seed * 1103515245 + 12345) % 2147483648
    return (math.floor(seed / 65536) % n) + 1
  end
  ns.randomCalls = 0
  local plain = ns.random
  ns.random = function(n) ns.randomCalls = ns.randomCalls + 1; return plain(n) end
  local scene = ns.Store.addScene("Trial")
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
  Rotation.peek(scene)
  local before = ns.randomCalls
  Rotation.peek(scene)
  eq(ns.randomCalls, before, "peek alone does not reshuffle")
  Store.updateLine(scene.id, scene.lines[1].id, { text = "changed" })
  Rotation.peek(scene)
  truthy(ns.randomCalls > before, "the bag was refilled after the edit")
end)

test("a deleted line is never drawn from a stale bag", function()
  local _, Store, Rotation, scene = setup({ "a", "b", "c" })
  Rotation.peek(scene)
  local gone = scene.lines[1]
  Store.deleteLine(scene.id, gone.id)
  for _ = 1, 10 do truthy(Rotation.next(scene).id ~= gone.id) end
end)

test("changing the scene drops the bag", function()
  local ns, Store, Rotation, scene = setup({ "a", "b", "c" })
  Rotation.peek(scene)
  local before = ns.randomCalls
  Store.updateScene(scene.id, { name = "Renamed" })
  Rotation.peek(scene)
  truthy(ns.randomCalls > before, "refilled after the scene change")
end)

test("switching voice drops the bags", function()
  local ns, Store, Rotation, scene = setup({ "a", "b", "c" })
  Rotation.peek(scene)
  local home = Store.voice().key
  Store.useVoice(Store.newVoice("Other").key)
  Store.useVoice(home)
  local before = ns.randomCalls
  Rotation.peek(scene)
  truthy(ns.randomCalls > before, "refilled after the voice switch")
end)

test("no repeat across an edit when more than one line is enabled", function()
  for round = 1, 30 do
    local _, Store, Rotation, scene = setup({ "a", "b", "c" })
    for _ = 1, round do Rotation.next(scene) end
    local last = Rotation.next(scene)
    Store.updateLine(scene.id, scene.lines[1].id, { text = "edited" .. round })
    truthy(Rotation.next(scene).id ~= last.id, "repeat after edit, round " .. round)
  end
end)

test("a lone acceptable line is always found, wherever the bag stands", function()
  for lines = 2, 4 do
    for consumed = 0, lines - 1 do
      for target = 1, lines do
        local texts = {}
        for i = 1, lines do texts[i] = "line" .. i end
        local _, _, Rotation, scene = setup(texts)
        for _ = 1, consumed do Rotation.next(scene) end
        local want = scene.lines[target].id
        local line = Rotation.next(scene, function(l) return l.id == want end)
        truthy(line and line.id == want, "lines " .. lines .. " consumed " .. consumed .. " target " .. target)
      end
    end
  end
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
  local ns, _, Rotation, scene = setup({ "a", "b", "c" })
  Rotation.peek(scene)
  local before = ns.randomCalls
  Rotation.reset(scene.id)
  Rotation.peek(scene)
  truthy(ns.randomCalls > before, "refilled after reset")
end)

test("editing a voice setting keeps the rotation: the line just said is not said again at once", function()
  local ns, Store, Rotation, scene = setup({ "one", "two", "three" })
  ns.random = function() return 1 end   -- every shuffle comes out the same: a fresh bag would repeat
  local seen = {}
  local first = Rotation.next(scene)
  seen[first.id] = true
  Store.updateVoice(Store.voice().key, { dialectStrength = 50 })
  for _ = 1, 2 do
    local line = Rotation.next(scene)
    truthy(not seen[line.id], "a line came round again before the others: " .. line.text)
    seen[line.id] = true
    Store.updateVoice(Store.voice().key, { fallbackTarget = "friend" })
  end
end)

test("a line said through the Speaker is not said again straight after the dialect slider moves", function()
  local ns, Store, _, scene = setup({ "one", "two" })
  eq(ns.Speaker.play(scene, {}, { hardware = true }), "said")
  local first = sent()[1].text
  Store.updateVoice(Store.voice().key, { dialectStrength = 50 })
  eq(ns.Speaker.play(Store.scene(scene.id), {}, { hardware = true }), "said")
  local second = sent()[1].text
  truthy(first ~= second, "the same line twice in a row: " .. first)
end)

test("switching the active voice still starts every rotation afresh", function()
  local ns, Store, Rotation, scene = setup({ "one", "two", "three" })
  Rotation.next(scene)
  local other = Store.newVoice("Other")
  local key = Store.voice().key
  Store.useVoice(other.key)
  Store.useVoice(key)
  -- A fresh bag: the next draw is a refill, which spends shuffle rolls.
  local before = ns.randomCalls
  Rotation.next(Store.scene(scene.id))
  truthy(ns.randomCalls > before, "the bag was refilled after the switch")
end)

test("a line refused at a refill does not let the line just said come straight round again", function()
  -- Three lines, one of them never fits (a condition): the two that fit must still alternate,
  -- even when the refused one is drawn last in a bag and the refill puts the last said line first.
  for seed = 1, 40 do
    local ns, _, Rotation, scene = setup({ "a", "b", "never" })
    local s = seed
    ns.random = function(n)
      s = (s * 1103515245 + 12345) % 2147483648
      return (math.floor(s / 65536) % n) + 1
    end
    local previous
    for i = 1, 60 do
      local line = Rotation.next(scene, function(l) return l.text ~= "never" end)
      truthy(line and line.text ~= "never")
      if previous then truthy(line.id ~= previous, "seed " .. seed .. ": the same line twice running on draw " .. i) end
      previous = line.id
    end
  end
end)
