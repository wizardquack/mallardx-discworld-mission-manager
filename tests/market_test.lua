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

test("job-completion pattern is not end-anchored", function()
  local h = harness()
  local pat
  for _, e in ipairs(h.triggers) do
    if e.pat:find("completing this job", 1, true) then pat = e.pat end
  end
  assert(pat, "completion trigger registered")
  assert(pat:sub(-1) ~= "$",
    "must not require the line to end at 'this job.' — delivery award lines append reimbursement text")
end)

test("real delivery-job award line matches and captures the xp", function()
  -- Actual line from the game log (2026-07-10); the reimbursement clause after
  -- the period is what broke the old end-anchored pattern.
  local line = "You have been awarded 16800 experience points for completing this job.  Report to Mr Werks to collect A$8.50 and A$25 reimbursement."
  -- Lua-pattern mirror of the fixed (un-anchored) Rust completion regex.
  local xp = line:match("^You have been awarded ([%d,]+) experience points for .*completing this job%.")
  eq(xp, "16800", "captures the xp despite the trailing reimbursement text")
end)

-- ── Job-board enrichment ────────────────────────────────────────────────

test("enrich_board_row linkifies the name and appends the annotation", function()
  local spans = market.enrich_board_row("BA", "Advertising Manager", { xp = 24000, rate = 0 })
  eq(spans[1].text, "BA) ", "code prefix preserved")
  eq(spans[2].text, "Advertising Manager", "name span")
  eq(spans[2].send, "apply for ba", "clicking the name sends the lowercased code")
  assert(spans[3].text:find("(24,000 xp, 0 xp/hr)", 1, true), "annotation shows xp and rate")
end)

test("board annotations align across rows of different name lengths", function()
  local function ann_col(spans)
    local lead = spans[3].text:match("^( *)")
    return #spans[2].text + #lead   -- ASCII names → # is display width
  end
  local short = market.enrich_board_row("BB", "Gofer", { xp = 6400, rate = 0 })
  local long  = market.enrich_board_row("HB", "Expert Street Maintenance Technician", { xp = 188000, rate = 0 })
  eq(ann_col(short), ann_col(long), "annotation starts at the same column for every row")
end)

test("enrich_board_row shows an em dash for unknown XP", function()
  local spans = market.enrich_board_row("HA", "Some Variable Job", { xp = nil, rate = 0 })
  assert(spans[3].text:find("(— xp, 0 xp/hr)", 1, true), "unknown xp renders as an em dash")
end)

test("enrich_board_row still linkifies an unrecognised job (no info)", function()
  local spans = market.enrich_board_row("ZZ", "Mystery Job", nil)
  eq(#spans, 2, "no annotation span without info")
  eq(spans[2].send, "apply for zz", "still clickable")
end)

test("install registers the board enricher and dispatches through replace/span/info", function()
  local h = { replaces = {}, spans = {} }
  local dummy = setmetatable({}, { __concat = function(a) return a end })
  market.install({
    trigger = function() end,
    on_send = function() end,
    engine = { register = function() end, start = function() end,
               complete_active = function() end, cancel_active = function() end },
    replace = function(pat, fn) h.replaces[#h.replaces + 1] = { pat = pat, fn = fn } end,
    span = function(text, opts) h.spans[#h.spans + 1] = { text = text, opts = opts }; return dummy end,
    info = function(_key) return { xp = 24000, rate = 0 } end,
  })
  eq(#h.replaces, 1, "one board replace registered")
  assert(h.replaces[1].pat:find("BMH", 1, true), "board pattern targets B/M/H codes")
  -- Fire the callback with a synthetic board match: "BA) Advertising Manager".
  h.replaces[1].fn({ [1] = "BA", [2] = "Advertising Manager" })
  eq(h.spans[1].text, "BA) ", "prefix span emitted")
  eq(h.spans[2].text, "Advertising Manager", "name span emitted")
  eq(h.spans[2].opts.send, "apply for ba", "name span is clickable with the lowercased code")
  assert(h.spans[3].text:find("24,000 xp", 1, true), "annotation span emitted with looked-up xp")
end)

test("clicking a board link (apply for <code>) latches and starts the right job", function()
  local starts, triggers, observers = {}, {}, {}
  local board_fn
  local dummy = setmetatable({}, { __concat = function(a) return a end })
  market.install({
    trigger = function(pat, cb) triggers[#triggers + 1] = { pat = pat, cb = cb } end,
    on_send = function(pat, cb) observers[#observers + 1] = { pat = pat, cb = cb } end,
    engine = { register = function() end, start = function(key) starts[#starts + 1] = key end,
               complete_active = function() end, cancel_active = function() end },
    replace = function(_pat, fn) board_fn = fn end,
    span = function() return dummy end,
    info = function() return { xp = 16800, rate = 0 } end,
  })
  local function find2(list, needle)
    for _, e in ipairs(list) do if e.pat:find(needle, 1, true) then return e.cb end end
    error("no handler matching " .. needle)
  end
  board_fn({ [1] = "MB", [2] = "Delivery Lackey" })   -- read the board: learn code mb -> job
  find2(observers, "apply for")({ [1] = "mb" })       -- click the link: sends "apply for mb"
  find2(triggers, "employment writ")({})              -- writ arrives: start the latched job
  eq(#starts, 1, "exactly one start")
  eq(starts[1], "market_delivery_lackey", "started the job latched via its board code")
end)

print(string.format("\n%d passed", passed))
