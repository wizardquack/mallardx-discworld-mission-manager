package.path = "./src/?.lua;" .. package.path
local xp = require("xp")

local passed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("PASS: " .. name)
  else print("FAIL: " .. name .. " — " .. tostring(err)); os.exit(1) end
end
local function eq(got, want, ctx)
  assert(got == want, (ctx or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

local function def(over)
  local d = { key="k", family="f", label="L", seed_xp=6400, cooldown=3600,
              cooldown_from="complete", variable_xp=false }
  for k,v in pairs(over or {}) do d[k] = v end
  return d
end
local function st(over)
  local s = { count=0, observed_xp=nil, est_time=nil, active_since=nil, resets={}, data=nil }
  for k,v in pairs(over or {}) do s[k] = v end
  return s
end

test("effective uses seed when never completed", function()
  eq(xp.effective(def(), st()), 6400)
end)

test("effective prefers observed once completed", function()
  eq(xp.effective(def(), st({ count=1, observed_xp=5000 })), 5000)
end)

test("effective halves per pending cooldown", function()
  eq(xp.effective(def(), st({ resets={100} })), 3200)          -- one pending -> /2
  eq(xp.effective(def(), st({ resets={100,200} })), 1600)      -- two pending -> /4
  eq(xp.effective(def(), st({ count=1, observed_xp=8000, resets={1} })), 4000)  -- observed base halved
end)

test("effective is nil for variable mission never observed", function()
  eq(xp.effective(def({ variable_xp=true }), st()), nil)
end)

test("effective uses observed for variable mission", function()
  eq(xp.effective(def({ variable_xp=true }), st({ count=1, observed_xp=42000 })), 42000)
end)

test("rate is xp per cooldown window over measured time", function()
  -- effective 6400, est 240 + travel 120 = 360s; 6400/360*3600 = 64000
  eq(xp.rate(def(), st({ count=1, observed_xp=6400, est_time=240 }), 120), 64000)
end)

test("rate is zero without a measured time", function()
  eq(xp.rate(def(), st({ count=1, observed_xp=6400 }), 120), 0)
end)

test("rate is zero when effective xp is unknown", function()
  eq(xp.rate(def({ variable_xp=true }), st({ est_time=240 }), 120), 0)
end)

test("update_time seeds then EWMAs toward recent", function()
  eq(xp.update_time(nil, 200), 200)
  eq(xp.update_time(200, 300), 230)   -- 200*0.7 + 300*0.3
end)

print(string.format("\n%d passed", passed))
