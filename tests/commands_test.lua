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
  active = { { key = "sausages", label = "Sam Slager sausages", elapsed = 75 } },
  ready = { { key="market_gofer", label="Gofer", xp=6400, rate=64000 } },
  cooling = { { key="letter_a", label="DLA — Close by; smudged address", xp=12800, rate=9000, ready_at=5000, remaining=125 } },
}

-- Two concurrently active missions (one per family, as the game allows).
local SNAP_TWO_ACTIVE = {
  character = "Wizard",
  active = {
    { key = "market_lackey", label = "Delivery Lackey", elapsed = 600 },
    { key = "letter_c", label = "DLC — Close by; vague address", elapsed = 75 },
  },
  ready = {}, cooling = {},
}

test("help_spec documents the subcommands and the /mm alias", function()
  local spec = commands.help_spec()
  local rows = {}
  for _, r in ipairs(spec.rows) do rows[#rows + 1] = r[1] end
  assert(contains(rows, "missions list"), "documents list")
  assert(contains(rows, "missions status"), "documents status")
  assert(contains(rows, "missions reset"), "documents reset")
  eq(spec.aliases[1], "mm", "documents the alias")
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

test("status lists every concurrently active mission", function()
  local lines = commands.render_status(SNAP_TWO_ACTIVE)
  eq(#lines, 2, "one line per active mission")
  assert(contains(lines, "Delivery Lackey"), "first active shown")
  assert(contains(lines, "DLC — Close by; vague address"), "second active shown")
end)

test("list leads with an Active section when missions are running", function()
  local lines = commands.render_list(SNAP_TWO_ACTIVE)
  eq(lines[1], "Active:", "active section first")
  assert(contains(lines, "Delivery Lackey"), "active row present")
  local no_active = { character="W", active=nil, ready={}, cooling={} }
  eq(commands.render_list(no_active)[1], "Ready:", "no Active section when idle")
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
    help = function(spec)
      for _, r in ipairs(spec.rows) do h.notes[#h.notes+1] = "/" .. r[1] end
    end,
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

test("bare cancel with one active clears it, passing its key", function()
  local h = { cleared = {}, notes = {} }
  local handlers = {}
  commands.install({
    command = function(name, fn) handlers[name] = fn end,
    note = function(t) h.notes[#h.notes + 1] = t end,
    snapshot = function() return SNAP end,
    clear_cooldowns = function() end,
    clear_active = function(key) h.cleared[#h.cleared + 1] = key; return "Sam Slager sausages" end,
    now = function() return 0 end, confirm_window = 10,
  })
  handlers["missions"](cmd("cancel"))
  eq(#h.cleared, 1, "clear_active invoked")
  eq(h.cleared[1], "sausages", "the single active's key is passed explicitly")
  assert(contains(h.notes, "Cancelled active mission: Sam Slager sausages"), "confirms what was cancelled")
end)

test("bare cancel with several actives lists them instead of guessing", function()
  local h = { cleared = {}, notes = {} }
  local handlers = {}
  commands.install({
    command = function(name, fn) handlers[name] = fn end,
    note = function(t) h.notes[#h.notes + 1] = t end,
    snapshot = function() return SNAP_TWO_ACTIVE end,
    clear_cooldowns = function() end,
    clear_active = function(key) h.cleared[#h.cleared + 1] = key; return "x" end,
    now = function() return 0 end, confirm_window = 10,
  })
  handlers["missions"](cmd("cancel"))
  eq(#h.cleared, 0, "nothing cancelled without an explicit key")
  assert(contains(h.notes, "Several missions are active"), "explains the ambiguity")
  assert(contains(h.notes, "/missions cancel market_lackey"), "offers each key")
  assert(contains(h.notes, "/missions cancel letter_c"), "offers each key")
end)

test("cancel <key> clears exactly that mission; unknown key says so", function()
  local h = { cleared = {}, notes = {} }
  local handlers = {}
  commands.install({
    command = function(name, fn) handlers[name] = fn end,
    note = function(t) h.notes[#h.notes + 1] = t end,
    snapshot = function() return SNAP_TWO_ACTIVE end,
    clear_cooldowns = function() end,
    clear_active = function(key)
      h.cleared[#h.cleared + 1] = key
      if key == "letter_c" then return "DLC — Close by; vague address" end
      return nil
    end,
    now = function() return 0 end, confirm_window = 10,
  })
  handlers["missions"](cmd("cancel letter_c"))
  eq(h.cleared[1], "letter_c", "explicit key passed through")
  assert(contains(h.notes, "Cancelled active mission: DLC"), "confirms the targeted cancel")
  h.notes = {}
  handlers["missions"](cmd("cancel bogus"))
  eq(#h.cleared, 1, "no clear attempted for an unmatched token")
  assert(contains(h.notes, "No active mission matches 'bogus'."), "typo'd token is called out")
end)

test("cancel accepts a case-insensitive label fragment", function()
  local h = { cleared = {}, notes = {} }
  local handlers = {}
  commands.install({
    command = function(name, fn) handlers[name] = fn end,
    note = function(t) h.notes[#h.notes + 1] = t end,
    snapshot = function() return SNAP_TWO_ACTIVE end,
    clear_cooldowns = function() end,
    clear_active = function(key) h.cleared[#h.cleared + 1] = key; return "Delivery Lackey" end,
    now = function() return 0 end, confirm_window = 10,
  })
  handlers["missions"](cmd("cancel lackey"))
  eq(h.cleared[1], "market_lackey", "fragment resolves to the matching active's key")
  h.notes = {}
  -- "c" appears in both market_lackey and letter_c → ambiguous, lists both.
  handlers["missions"](cmd("cancel c"))
  eq(#h.cleared, 1, "ambiguous fragment cancels nothing")
  assert(contains(h.notes, "matches several active missions"), "ambiguity explained")
  assert(contains(h.notes, "/missions cancel market_lackey"), "offers exact keys")
  assert(contains(h.notes, "/missions cancel letter_c"), "offers exact keys")
end)

test("resolve prefers an exact key over substring hits", function()
  local rows = {
    { key = "letter_c", label = "DLC" },
    { key = "letter_cc", label = "DLCC" },  -- substring-contains "letter_c"
  }
  local hit = commands.resolve("letter_c", rows)
  eq(hit.key, "letter_c", "exact key wins despite multiple substring matches")
end)

test("reset accepts a label fragment and validates unknown tokens", function()
  local h = { cleared = {}, notes = {} }
  local handlers = {}
  commands.install({
    command = function(name, fn) handlers[name] = fn end,
    note = function(t) h.notes[#h.notes + 1] = t end,
    snapshot = function() return SNAP end,
    clear_cooldowns = function(key) h.cleared[#h.cleared + 1] = key end,
    now = function() return 0 end, confirm_window = 10,
  })
  handlers["missions"](cmd("reset dla"))   -- matches the cooling "DLA — …" label
  eq(h.cleared[1], "letter_a", "fragment resolves against every band")
  assert(contains(h.notes, "Cleared cooldown: DLA"), "confirms with the label, not the key")
  h.notes = {}
  handlers["missions"](cmd("reset zzz"))
  eq(#h.cleared, 1, "unknown token clears nothing")
  assert(contains(h.notes, "No mission matches 'zzz'."), "unknown token reported")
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
