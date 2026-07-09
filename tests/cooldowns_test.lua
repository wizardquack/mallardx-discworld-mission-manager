package.path = "./src/?.lua;" .. package.path
local cooldowns = require("cooldowns")

local passed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("PASS: " .. name)
  else print("FAIL: " .. name .. " — " .. tostring(err)); os.exit(1) end
end
local function eq(got, want, ctx)
  assert(got == want, (ctx or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

-- Fake clock + fake timer the test can fire by hand.
local function harness(start_now)
  local h = { now = start_now or 1000, timers = {}, seq = 0, cleared = {}, wakes = 0 }
  h.set_timer = function(delay, cb)
    h.seq = h.seq + 1
    local id = h.seq
    h.timers[id] = { delay = delay, cb = cb, id = id }
    return h.timers[id]
  end
  h.clear_timer = function(handle)
    if handle then h.cleared[handle.id] = true; h.timers[handle.id] = nil end
  end
  h.fire = function(handle) handle.cb() end   -- simulate the timer elapsing
  h.sched = cooldowns.make({
    now = function() return h.now end,
    set_timer = h.set_timer,
    clear_timer = h.clear_timer,
    on_wake = function() h.wakes = h.wakes + 1 end,
  })
  return h
end

test("arm schedules a wake at the delta to the timestamp", function()
  local h = harness(1000)
  h.sched.arm(1150)
  local t = h.timers[1]
  assert(t ~= nil, "a timer was set")
  eq(t.delay, 150, "delay is ts - now")
end)

test("arm(nil) clears without scheduling", function()
  local h = harness(1000)
  h.sched.arm(1150)
  h.sched.arm(nil)
  eq(h.cleared[1], true, "first timer cleared")
  eq(next(h.timers), nil, "no timer pending")
end)

test("re-arm replaces the pending timer", function()
  local h = harness(1000)
  h.sched.arm(1150)
  h.sched.arm(1100)
  eq(h.cleared[1], true, "old timer cleared")
  eq(h.timers[2].delay, 100, "new timer set for the earlier time")
end)

test("past timestamps clamp the delay to zero", function()
  local h = harness(1000)
  h.sched.arm(900)
  eq(h.timers[1].delay, 0, "negative delta clamps to 0")
end)

test("firing the armed timer invokes on_wake", function()
  local h = harness(1000)
  h.sched.arm(1150)
  h.fire(h.timers[1])
  eq(h.wakes, 1, "on_wake called once")
end)

print(string.format("\n%d passed", passed))
