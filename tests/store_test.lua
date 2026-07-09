package.path = "./src/?.lua;" .. package.path
local store = require("store")

local passed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("PASS: " .. name)
  else print("FAIL: " .. name .. " — " .. tostring(err)); os.exit(1) end
end
local function eq(got, want, ctx)
  assert(got == want, (ctx or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

local function backend(seed)
  local data = seed or {}
  return {
    data = data,
    get = function(k) return data[k] end,
    set = function(k, v) data[k] = v end,
  }
end

test("load returns empty table when nothing saved", function()
  local s = store.make(backend())
  local m = s.load("Wizard")
  eq(type(m), "table")
  eq(next(m), nil, "empty")
end)

test("save then load round-trips a mission", function()
  local b = backend()
  local s = store.make(b)
  s.save("Wizard", { market_gofer = { count=2, observed_xp=5000, est_time=240, active_since=nil, resets={111,222}, data=nil } })
  local m = store.make(b).load("Wizard")
  eq(m.market_gofer.count, 2)
  eq(m.market_gofer.observed_xp, 5000)
  eq(m.market_gofer.resets[1], 111)
  eq(m.market_gofer.resets[2], 222)
end)

test("load discards a non-table blob", function()
  local s = store.make(backend({ ["mission_state/Wizard"] = "corrupt" }))
  local m = s.load("Wizard")
  eq(next(m), nil, "empty on corruption")
end)

test("load drops malformed per-mission entries but keeps good ones", function()
  local s = store.make(backend({ ["mission_state/Wizard"] = {
    good = { count=1, resets={10} },
    bad  = "nope",
  } }))
  local m = s.load("Wizard")
  eq(m.good.count, 1)
  eq(m.bad, nil, "bad entry dropped")
end)

test("load coerces resets to numeric array and clamps count", function()
  local s = store.make(backend({ ["mission_state/Wizard"] = {
    k = { count=-5, resets={ 10, "x", 20 } },
  } }))
  local m = s.load("Wizard")
  eq(m.k.count, 0, "negative count clamped")
  eq(#m.k.resets, 2, "non-number reset dropped")
  eq(m.k.resets[1], 10)
  eq(m.k.resets[2], 20)
end)

test("per-character isolation", function()
  local b = backend()
  local s = store.make(b)
  s.save("Wizard", { k = { count=1, resets={} } })
  s.save("Witch",  { k = { count=9, resets={} } })
  eq(store.make(b).load("Wizard").k.count, 1)
  eq(store.make(b).load("Witch").k.count, 9)
end)

test("nil and empty char share the _unknown bucket", function()
  local b = backend()
  local s = store.make(b)
  s.save(nil, { k = { count=3, resets={} } })
  eq(store.make(b).load("").k.count, 3, "empty-string load reads the nil-saved _unknown bucket")
end)

print(string.format("\n%d passed", passed))
