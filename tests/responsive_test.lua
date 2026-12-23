-- The settings page re-flows when the window is resized, and the wheel tab centers its content.
local test = guardedTest   -- every test here also fails on an error the guard caught and printed

local function loaded(w, h)
  local ns = fresh()
  ns.Store.load({ settings = { window = { w = w or 820, h = h or 700, scale = 1 } } }, {}, "Aria-Realm")
  ns.Bus.emit("addon.loaded")
  truthy(ns.Window.open("settings"))
  return ns, ns.SettingsView
end

local function shownChain(o)
  while o do
    if o.shown == false then return false end
    o = o.parent
  end
  return true
end

local function isAncestor(a, b)
  local p = b.parent
  while p do
    if p == a then return true end
    p = p.parent
  end
  return false
end

----------------------------------------------------------------------------------------------------
-- ScenePage.flow with center
----------------------------------------------------------------------------------------------------

test("ScenePage.flow centers each row on request and wraps exactly as before", function()
  local ns = fresh()
  local parent = CreateFrame("Frame", nil, UIParent)
  parent:SetSize(200, 100)
  parent:SetPoint("CENTER")
  local pl, pb = rect(parent)
  local function items()
    local out = {}
    for i = 1, 3 do
      local f = CreateFrame("Frame", nil, parent)
      f:SetSize(80, 20)
      out[i] = { frame = f }
    end
    return out
  end
  -- Without center: rows hug the left, as they always have.
  local a = items()
  eq(ns.ScenePage.flow(parent, a, 200, 0, 10), 50)
  local a1 = rect(a[1].frame); eq(a1, pl)
  local a2 = rect(a[2].frame); eq(a2, pl + 90)
  local l3, b3 = rect(a[3].frame)
  eq(l3, pl); eq(b3, pb + 100 - 50)
  -- With center: each row is centered in the width; the wrap and the height are unchanged.
  local c = items()
  eq(ns.ScenePage.flow(parent, c, 200, 0, 10, true), 50)
  local c1 = rect(c[1].frame); eq(c1, pl + 15)   -- row of 80 + 10 + 80 = 170, offset (200 - 170) / 2
  local c2 = rect(c[2].frame); eq(c2, pl + 15 + 90)
  local cl3, cb3 = rect(c[3].frame)
  eq(cl3, pl + 60)                     -- a lone 80 in 200: offset 60
  eq(cb3, pb + 100 - 50)
  -- An item wider than the width still hugs the left rather than hanging off either side.
  local wide = CreateFrame("Frame", nil, parent)
  wide:SetSize(250, 20)
  eq(ns.ScenePage.flow(parent, { { frame = wide } }, 200, 0, 10, true), 20)
  local wl = rect(wide); eq(wl, pl)
  -- Nothing to place is no height.
  eq(ns.ScenePage.flow(parent, {}, 200, 0, 10, true), 0)
end)

----------------------------------------------------------------------------------------------------
-- The wheel tab
----------------------------------------------------------------------------------------------------

test("the wheel tab centers the wheel, its texts and its buttons in the card", function()
  for _, w in ipairs({ 720, 1000, 1400 }) do
    local ns, S = loaded(w)
    local preview = S.wheel.preview
    local diagram = preview.frame.parent
    local card = diagram.parent
    local cl, cb, cw, ch = rect(card)
    truthy(cl, "the card has a rect at window width " .. w)
    local function centered(f, what)
      local l, b, fw, fh = rect(f)
      truthy(l, what .. " has a rect at window width " .. w)
      local off = math.abs((l + fw / 2) - (cl + cw / 2))
      truthy(off <= 0.01, what .. " is centered at window width " .. w .. " (off by " .. off .. ")")
    end
    centered(diagram, "the wheel")
    centered(S.wheel.title.frame, "the page name")
    centered(S.wheel.binding.frame, "the key binding")
    -- The buttons sit centered under the texts.
    local el, eb, ew, eh = rect(S.wheel.edit.frame)
    local bl, bb, bw, bh = rect(S.wheel.bind.frame)
    truthy(el and bl, "the buttons have rects at window width " .. w)
    local off = math.abs((math.min(el, bl) + math.max(el + ew, bl + bw)) / 2 - (cl + cw / 2))
    truthy(off <= 0.01, "the buttons are centered at window width " .. w .. " (off by " .. off .. ")")
    -- The texts read centered too, not just sit centered.
    eq(S.wheel.title.fontString:GetJustifyH(), "CENTER")
    eq(S.wheel.binding.fontString:GetJustifyH(), "CENTER")
    -- And the whole card stays inside its group.
    truthy(within(card, S.groups.wheel.frame), "the card fits the group at window width " .. w)
  end
end)

test("the wheel preview follows the scale setting and never outgrows its box", function()
  local ns, S = loaded()
  local preview = S.wheel.preview
  local diagram = preview.frame.parent
  local fit = math.min(diagram:GetWidth(), diagram:GetHeight()) / 2 - 5
  ns.Store.setWheelScale(1.5)
  S.refresh()
  truthy(math.abs(preview.radius - 45) < 0.001, "the preview follows the scale up (radius " .. preview.radius .. ")")
  truthy(preview.radius <= fit, "the preview still fits its box at the largest scale")
  ns.Store.setWheelScale(0.6)
  S.refresh()
  truthy(math.abs(preview.radius - 18) < 0.001, "the preview follows the scale down (radius " .. preview.radius .. ")")
end)

----------------------------------------------------------------------------------------------------
-- Re-flow on resize
----------------------------------------------------------------------------------------------------

test("no settings group overflows or overlaps its text at the narrowest and widest windows", function()
  for _, w in ipairs({ 720, 1400 }) do
    local ns, S = loaded(w)
    for _, name in ipairs(S.order) do
      local group = S.groups[name]
      local gl, gb, gw, gh = rect(group.frame)
      truthy(gl and gw, "group " .. name .. " has a rect at window width " .. w)
      local strings = {}
      for _, d in ipairs(descendants(group.frame)) do
        local l, b, dw, dh = rect(d)
        if l and dw and dw > 0 then
          truthy(l + dw <= gl + gw + 1.5 and l >= gl - 1.5,
            name .. " overflows sideways at window width " .. w .. ": " .. tostring(d.name or d.kind))
          if d.kind == "fontstring" and shownChain(d) and dh and dh > 0 then
            strings[#strings + 1] = { o = d, l = l, b = b, w = dw, h = dh }
          end
        end
      end
      for i = 1, #strings do
        for j = i + 1, #strings do
          local a, c = strings[i], strings[j]
          if not isAncestor(a.o, c.o) and not isAncestor(c.o, a.o) then
            truthy(not (a.l < c.l + c.w - 1 and c.l < a.l + a.w - 1
              and a.b < c.b + c.h - 1 and c.b < a.b + a.h - 1),
              name .. " overlaps text at window width " .. w .. ": '" .. tostring(a.o.text):sub(1, 30)
                .. "' x '" .. tostring(c.o.text):sub(1, 30) .. "'")
          end
        end
      end
    end
  end
end)

test("resizing the window re-lays the page once the drag settles", function()
  local ns, S = loaded(820)
  local before = S.groups.wheel.frame:GetWidth()
  ns.Window.frame:SetSize(1200, 700)   -- what the grip does while dragged
  advance(0.1)                         -- the settle runs on the next frame
  local pad = ns.Theme.metric("pad")
  local inner = S.scroll:GetWidth() - 2 * pad
  eq(S.groups.wheel.frame:GetWidth(), inner)
  truthy(S.groups.wheel.frame:GetWidth() > before, "the page widened with the window")
  -- The wheel is still centered in its card after the re-flow.
  local preview = S.wheel.preview
  local card = preview.frame.parent.parent
  local cl, cb, cw, ch = rect(card)
  local dl, db, dw, dh = rect(preview.frame)
  truthy(math.abs((dl + dw / 2) - (cl + cw / 2)) <= 0.01, "the wheel stays centered after a resize")
  -- And the narrower way back also re-lays out.
  ns.Window.frame:SetSize(720, 700)
  advance(0.1)
  eq(S.groups.wheel.frame:GetWidth(), S.scroll:GetWidth() - 2 * pad)
  truthy(S.groups.wheel.frame:GetWidth() < before, "the page narrowed with the window")
end)
