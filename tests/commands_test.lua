package.path = "./src/?.lua;" .. package.path
local commands = require("commands")

local passed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("PASS: " .. name)
  else print("FAIL: " .. name .. " — " .. tostring(err)); os.exit(1) end
end
local function eq(got, want, ctx)
  assert(got == want, (ctx or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end
local function contains(lines, needle)
  for _, l in ipairs(lines) do if tostring(l):find(needle, 1, true) then return true end end
  return false
end
-- Mallard invokes a command callback with a LuaMatch object; the arg text is at
-- m.args. This double mirrors that contract so the dispatch tests exercise the
-- real shape (a plain string would not).
local function cmd(args) return { args = args } end

local SNAP = {
  character = "Wizard",
  active = { key = "sausages", label = "Sam Slager sausages", elapsed = 75 },
  ready = { { key="market_gofer", label="Gofer", xp=6400, rate=64000, apply_cmd="apply for Gofer" } },
  cooling = { { key="letter_a", label="DLA — Close by; smudged address", xp=12800, rate=9000, ready_at=5000, remaining=125 } },
}

test("render_help documents the subcommands and the /mm alias", function()
  local lines = commands.render_help()
  assert(contains(lines, "/missions list"), "documents list")
  assert(contains(lines, "/missions status"), "documents status")
  assert(contains(lines, "/missions reset"), "documents reset")
  assert(contains(lines, "/mm"), "documents the alias")
end)

test("list shows ready rate and cooling countdown", function()
  local lines = commands.render_list(SNAP)
  assert(contains(lines, "Gofer"), "ready row")
  assert(contains(lines, "64,000"), "rate formatted")
  assert(contains(lines, "02:05"), "remaining as MM:SS")
end)

test("list columns align by display width across multi-byte rows", function()
  -- One numeric-XP row and one unknown-XP row whose label contains an em dash.
  -- Padding must be by display width (utf8), so both rendered rows are the same
  -- number of visible columns and the XP / rate columns line up. Byte-based
  -- padding (the bug) would make the em-dash rows narrower.
  local snap = {
    character = "W", active = nil, cooling = {},
    ready = {
      { key = "a", label = "Plain label", xp = 6400, rate = 0 },
      { key = "b", label = "DLI — Difficult customer", xp = nil, rate = 0 },
    },
  }
  local lines = commands.render_list(snap)
  -- lines[1] = "Ready:", then one line per ready row.
  eq(utf8.len(lines[2]), utf8.len(lines[3]),
    "both ready rows render to equal display width, so columns align")
end)

test("status shows active elapsed or idle", function()
  assert(contains(commands.render_status(SNAP), "Sam Slager sausages"))
  local idle = { character="Wizard", active=nil, ready={}, cooling={} }
  assert(contains(commands.render_status(idle), "No active mission"))
end)

test("reset all requires two-stage confirm", function()
  local h = { cleared = {}, now = 100, notes = {} }
  local handlers = {}
  commands.install({
    command = function(name, fn) handlers[name] = fn end,
    note = function(t) h.notes[#h.notes+1] = t end,
    snapshot = function() return SNAP end,
    clear_cooldowns = function(key) h.cleared[#h.cleared+1] = key or "ALL" end,
    now = function() return h.now end,
    confirm_window = 10,
  })
  handlers["missions"](cmd("reset"))       -- first call: arm confirm, no clear
  eq(#h.cleared, 0, "not cleared yet")
  h.now = 105
  handlers["missions"](cmd("reset"))       -- within window: clears all
  eq(h.cleared[1], "ALL")
end)

test("registers /missions with a native /mm alias; bare and help show help", function()
  local h = { notes = {} }
  local handlers, metas = {}, {}
  commands.install({
    command = function(name, fn, meta) handlers[name] = fn; metas[name] = meta end,
    note = function(t) h.notes[#h.notes+1] = t end,
    snapshot = function() return SNAP end,
    clear_cooldowns = function() end,
    now = function() return 0 end, confirm_window = 10,
  })
  assert(handlers["missions"], "/missions registered")
  -- /mm is a native alias declared via the meta field, NOT a second command.
  eq(metas["missions"].aliases, "mm", "declares /mm via the aliases meta field")
  assert(handlers["mm"] == nil, "alias is not registered as a separate command")

  handlers["missions"](cmd(""))            -- bare -> help
  assert(contains(h.notes, "/missions list"), "bare command shows help")

  h.notes = {}
  handlers["missions"](cmd("help"))        -- explicit help
  assert(contains(h.notes, "/missions list"), "help subcommand shows help")

  -- A LuaMatch with no args field at all must also be tolerated.
  handlers["missions"]({})
  assert(#h.notes > 0, "no error on argless match object")
end)

test("reset all confirm expires outside the window", function()
  local h = { cleared = {}, now = 100, notes = {} }
  local handlers = {}
  commands.install({
    command = function(n, fn) handlers[n] = fn end,
    note = function(t) h.notes[#h.notes+1] = t end,
    snapshot = function() return SNAP end,
    clear_cooldowns = function(k) h.cleared[#h.cleared+1] = k or "ALL" end,
    now = function() return h.now end,
    confirm_window = 10,
  })
  handlers["missions"](cmd("reset"))   -- arm at t=100
  h.now = 111                          -- past the 10s window
  handlers["missions"](cmd("reset"))   -- must re-arm, NOT clear
  eq(#h.cleared, 0, "must not clear after the window expired")
  eq(#h.notes, 2, "two arm messages emitted")
end)

test("cancel clears the active mission via clear_active", function()
  local h = { cleared = 0, notes = {} }
  local handlers = {}
  commands.install({
    command = function(name, fn) handlers[name] = fn end,
    note = function(t) h.notes[#h.notes + 1] = t end,
    snapshot = function() return SNAP end,
    clear_cooldowns = function() end,
    clear_active = function() h.cleared = h.cleared + 1; return "Gofer" end,
    now = function() return 0 end, confirm_window = 10,
  })
  handlers["missions"](cmd("cancel"))
  eq(h.cleared, 1, "clear_active invoked")
  assert(contains(h.notes, "Cancelled active mission: Gofer"), "confirms what was cancelled")
end)

test("cancel with nothing active reports so", function()
  local handlers, notes = {}, {}
  commands.install({
    command = function(name, fn) handlers[name] = fn end,
    note = function(t) notes[#notes + 1] = t end,
    snapshot = function() return SNAP end,
    clear_cooldowns = function() end,
    clear_active = function() return nil end,
    now = function() return 0 end, confirm_window = 10,
  })
  handlers["missions"](cmd("cancel"))
  assert(contains(notes, "No active mission to cancel."), "reports nothing to cancel")
end)

test("reset <key> clears immediately", function()
  local h = { cleared = {} }
  local handlers = {}
  commands.install({
    command = function(name, fn) handlers[name] = fn end,
    note = function() end, snapshot = function() return SNAP end,
    clear_cooldowns = function(key) h.cleared[#h.cleared+1] = key or "ALL" end,
    now = function() return 0 end, confirm_window = 10,
  })
  handlers["missions"](cmd("reset market_gofer"))
  eq(h.cleared[1], "market_gofer")
end)

print(string.format("\n%d passed", passed))
