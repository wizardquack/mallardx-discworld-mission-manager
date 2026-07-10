package.path = "./src/?.lua;" .. package.path
local sausages = require("families.sausages")

local passed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("PASS: " .. name)
  else print("FAIL: " .. name .. " — " .. tostring(err)); os.exit(1) end
end
local function eq(got, want, ctx)
  assert(got == want, (ctx or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

local function harness()
  local h = { triggers = {}, calls = {}, registered = {} }
  sausages.install({
    trigger = function(pat, cb) h.triggers[#h.triggers+1] = { pat=pat, cb=cb } end,
    engine = {
      register = function(def) h.registered[def.key] = def end,
      start = function(key, data) h.calls[#h.calls+1] = { "start", key, data } end,
      complete_active = function(fam, opts) h.calls[#h.calls+1] = { "complete", fam, opts and opts.xp } end,
      cancel_active = function(fam) h.calls[#h.calls+1] = { "cancel", fam } end,
    },
  })
  return h
end
local function find(list, needle)
  for _, e in ipairs(list) do if e.pat:find(needle, 1, true) then return e.cb end end
  error("no handler matching " .. needle)
end

test("single variable sausages definition", function()
  local defs = sausages.definitions()
  eq(#defs, 1)
  eq(defs[1].key, "sausages")
  eq(defs[1].variable_xp, true)
  eq(defs[1].family, "sausages")
  eq(defs[1].cooldown, 3600)
  eq(defs[1].cooldown_from, "complete")
  assert(defs[1].seed_xp == nil, "seed_xp should be nil")
  eq(defs[1].label, "Sam Slager sausages")
end)

test("offer line starts with amount+critter in data", function()
  local h = harness()
  find(h.triggers, "fresh")({ [1] = "12", [2] = "badger" })
  eq(h.calls[1][1], "start"); eq(h.calls[1][2], "sausages")
  eq(h.calls[1][3].amount, 12); eq(h.calls[1][3].critter, "badger")
end)

test("award line completes with observed xp", function()
  local h = harness()
  find(h.triggers, "completing this order")({ [1] = "34,560" })
  eq(h.calls[1][1], "complete"); eq(h.calls[1][2], "sausages"); eq(h.calls[1][3], 34560)
end)

test("Sam busy cancels", function()
  local h = harness()
  find(h.triggers, "later")({})
  eq(h.calls[1][1], "cancel"); eq(h.calls[1][2], "sausages")
end)

test("order-completion pattern is not end-anchored", function()
  local h = harness()
  local pat
  for _, e in ipairs(h.triggers) do
    if e.pat:find("completing this order", 1, true) then pat = e.pat end
  end
  assert(pat, "completion trigger registered")
  assert(pat:sub(-1) ~= "$", "award line may append a reimbursement/collection clause")
end)

print(string.format("\n%d passed", passed))
