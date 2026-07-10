package.path = "./src/?.lua;" .. package.path
local letters = require("families.letters")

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
  local h = { triggers = {}, sends = {}, calls = {}, registered = {} }
  letters.install({
    trigger = function(pat, cb) h.triggers[#h.triggers+1] = { pat=pat, cb=cb } end,
    on_send = function(pat, cb) h.sends[#h.sends+1] = { pat=pat, cb=cb } end,
    engine = {
      register = function(def) h.registered[def.key] = def end,
      start = function(key, data) h.calls[#h.calls+1] = { "start", key } end,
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

test("definitions cover DLA–DLI with seeds and variable difficult letter", function()
  local defs = letters.definitions()
  eq(#defs, 9, "nine letters")
  local by_key = {}
  for _, d in ipairs(defs) do by_key[d.key] = d end
  eq(by_key["letter_a"].seed_xp, 12800)
  eq(by_key["letter_a"].apply_cmd, "offer to deliver DLA")
  eq(by_key["letter_i"].variable_xp, true, "difficult letter is variable")
  eq(by_key["letter_a"].family, "letters")
  eq(by_key["letter_d"].seed_xp, 47823)
  eq(by_key["letter_i"].seed_xp, 40000)
end)

test("offer then hand-over starts the latched letter", function()
  local h = harness()
  find(h.sends, "offer to deliver")({ [1] = "c" })
  find(h.triggers, "grabs a")({})
  eq(h.calls[1][1], "start")
  eq(h.calls[1][2], "letter_c")
end)

test("award line completes the active letter with observed xp", function()
  local h = harness()
  find(h.triggers, "delivering this letter")({ [1] = "47,823" })
  eq(h.calls[1][1], "complete"); eq(h.calls[1][2], "letters"); eq(h.calls[1][3], 47823)
end)

test("offering the letter back cancels", function()
  local h = harness()
  find(h.triggers, "give a")({})
  eq(h.calls[1][1], "cancel"); eq(h.calls[1][2], "letters")
end)

test("letter-completion pattern is not end-anchored", function()
  local h = harness()
  local pat
  for _, e in ipairs(h.triggers) do
    if e.pat:find("delivering this letter", 1, true) then pat = e.pat end
  end
  assert(pat, "completion trigger registered")
  assert(pat:sub(-1) ~= "$", "award line may append a reimbursement/collection clause")
end)

print(string.format("\n%d passed", passed))
