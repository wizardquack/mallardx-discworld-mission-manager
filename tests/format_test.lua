package.path = "./src/?.lua;" .. package.path
local format = require("format")

local passed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("PASS: " .. name)
  else print("FAIL: " .. name .. " — " .. tostring(err)); os.exit(1) end
end
local function eq(got, want, ctx)
  assert(got == want, (ctx or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

test("thousands groups digits", function()
  eq(format.thousands(6400), "6,400")
  eq(format.thousands(188000), "188,000")
  eq(format.thousands(0), "0")
  eq(format.thousands(999), "999")
end)

test("clock is MM:SS under an hour", function()
  eq(format.clock(0), "00:00")
  eq(format.clock(59), "00:59")
  eq(format.clock(90), "01:30")
  eq(format.clock(3599), "59:59")
end)

test("clock is HH:MM:SS at/over an hour", function()
  eq(format.clock(3600), "01:00:00")
  eq(format.clock(7325), "02:02:05")
end)

test("clock clamps negatives to zero", function()
  eq(format.clock(-5), "00:00")
end)

test("duration is compact human text", function()
  eq(format.duration(12), "12s")
  eq(format.duration(150), "2m 30s")
  eq(format.duration(3900), "1h 5m")
end)

print(string.format("\n%d passed", passed))
