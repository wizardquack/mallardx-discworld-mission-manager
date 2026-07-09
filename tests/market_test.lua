package.path = "./src/?.lua;" .. package.path
local market = require("families.market")

local passed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("PASS: " .. name)
  else print("FAIL: " .. name .. " — " .. tostring(err)); os.exit(1) end
end
local function eq(got, want, ctx)
  assert(got == want, (ctx or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

-- Capture registered triggers/observers and a mock engine.
local function harness()
  local h = { triggers = {}, sends = {}, calls = {}, registered = {} }
  local api = {
    trigger = function(pat, cb) h.triggers[#h.triggers+1] = { pat=pat, cb=cb } end,
    on_send = function(pat, cb) h.sends[#h.sends+1] = { pat=pat, cb=cb } end,
    engine = {
      register = function(def) h.registered[def.key] = def end,
      start = function(key, data) h.calls[#h.calls+1] = { "start", key, data } end,
      complete_active = function(fam, opts) h.calls[#h.calls+1] = { "complete", fam, opts and opts.xp } end,
      cancel_active = function(fam) h.calls[#h.calls+1] = { "cancel", fam } end,
    },
  }
  market.install(api)
  return h
end

-- Find the first registered handler (trigger or on_send) whose Lua-side helper
-- we exercise by feeding it a synthetic match. We look them up by substring of
-- the pattern to stay robust to exact regex wording.
local function find(list, needle)
  for _, e in ipairs(list) do if e.pat:find(needle, 1, true) then return e.cb end end
  error("no handler matching " .. needle)
end

test("definitions cover the 13 jobs with seeds", function()
  local defs = market.definitions()
  eq(#defs, 13, "thirteen jobs")
  local by_label = {}
  for _, d in ipairs(defs) do by_label[d.label] = d end
  eq(by_label["Gofer"].seed_xp, 6400)
  eq(by_label["Gofer"].family, "market")
  eq(by_label["Expert Street Maintenance Technician"].seed_xp, 188000)
  eq(by_label["Gofer"].apply_cmd, "apply for Gofer")
end)

test("applying then receiving a writ starts the latched job", function()
  local h = harness()
  -- latch via the outgoing command
  find(h.sends, "apply for")({ [1] = "gofer" })   -- case-insensitive
  -- writ confirmation line
  find(h.triggers, "employment writ")({})
  eq(h.calls[1][1], "start")
  eq(h.calls[1][2], "market_gofer")
end)

test("award line completes the active market mission with observed xp", function()
  local h = harness()
  find(h.triggers, "completing this job")({ [1] = "6,400" })
  eq(h.calls[1][1], "complete")
  eq(h.calls[1][2], "market")
  eq(h.calls[1][3], 6400, "commas stripped, number parsed")
end)

test("timeout and resign cancel the active market mission", function()
  local h = harness()
  find(h.triggers, "time has expired")({})
  eq(h.calls[1][1], "cancel"); eq(h.calls[1][2], "market")
  find(h.triggers, "Resigning your job")({})
  eq(h.calls[2][1], "cancel")
end)

print(string.format("\n%d passed", passed))
