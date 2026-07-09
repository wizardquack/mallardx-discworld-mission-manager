package.path = "./src/?.lua;" .. package.path
local engine_mod = require("engine")

local passed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("PASS: " .. name)
  else print("FAIL: " .. name .. " — " .. tostring(err)); os.exit(1) end
end
local function eq(got, want, ctx)
  assert(got == want, (ctx or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

-- In-memory backend + controllable clock/timer.
local function make_engine(over)
  local h = { now = 1000, timers = {}, seq = 0, notes = {}, changes = 0, data = {} }
  h.backend = { get = function(k) return h.data[k] end, set = function(k,v) h.data[k] = v end }
  local store = require("store").make(h.backend)
  h.set_timer = function(delay, cb) h.seq = h.seq + 1; h.timers[h.seq] = { delay=delay, cb=cb, id=h.seq }; return h.timers[h.seq] end
  h.clear_timer = function(handle) if handle then h.timers[handle.id] = nil end end
  h.fire_all_due = function()          -- fire every armed timer whose delay elapsed by now
    for id, t in pairs(h.timers) do t.cb() end
  end
  local deps = {
    now = function() return h.now end,
    set_timer = h.set_timer, clear_timer = h.clear_timer,
    store = store,
    notify = function(key) h.notes[#h.notes+1] = key end,
    on_change = function() h.changes = h.changes + 1 end,
  }
  for k,v in pairs(over or {}) do deps[k] = v end
  h.engine = engine_mod.make(deps)
  -- Register a couple of definitions.
  h.engine.register({ key="market_gofer", family="market", label="Gofer", seed_xp=6400, cooldown=3600, cooldown_from="complete", variable_xp=false, apply_cmd="apply for Gofer" })
  h.engine.register({ key="sausages", family="sausages", label="Sam Slager sausages", seed_xp=nil, cooldown=3600, cooldown_from="complete", variable_xp=true })
  h.engine.set_character("Wizard")
  return h
end

test("start then complete records a cooldown and observed xp", function()
  local h = make_engine()
  h.engine.start("market_gofer")
  h.now = 1240                       -- 240s later
  h.engine.complete_active("market", { xp = 6400 })
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(#snap.cooling, 1, "one mission cooling")
  eq(snap.cooling[1].key, "market_gofer")
  eq(snap.cooling[1].ready_at, 1240 + 3600, "cooldown from completion")
end)

test("complete with no active mission is a no-op", function()
  local h = make_engine()
  h.engine.complete_active("market", { xp = 6400 })
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(#snap.cooling, 0, "nothing recorded")
end)

test("double complete within the dedup window is ignored", function()
  local h = make_engine()
  h.engine.start("market_gofer")
  h.now = 1240
  h.engine.complete_active("market", { xp = 6400 })
  h.engine.start("market_gofer")            -- re-latch
  h.engine.complete_active("market", { xp = 6400 })  -- immediate duplicate award
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(#snap.cooling, 1, "still exactly one mission cooling")
  -- resets should hold a single expiry, not two
  eq(#(h.data["mission_state/Wizard"].market_gofer.resets), 1, "one cooldown, dup suppressed")
end)

test("a second completion after the dedup window records another cooldown", function()
  local h = make_engine()
  h.engine.start("market_gofer")
  h.now = 1240
  h.engine.complete_active("market", { xp = 6400 })   -- first cooldown at 4840
  h.now = 1243                                         -- > dedup_window (2s) later
  h.engine.start("market_gofer")
  h.engine.complete_active("market", { xp = 6400 })    -- second cooldown, not deduped
  eq(#(h.data["mission_state/Wizard"].market_gofer.resets), 2, "two cooldowns recorded")
end)

test("cancel clears active without a cooldown", function()
  local h = make_engine()
  h.engine.start("market_gofer")
  h.engine.cancel_active("market")
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(snap.active, nil, "no active mission")
  eq(#snap.cooling, 0, "no cooldown")
end)

test("wake sweep moves an expired mission to ready and notifies", function()
  local h = make_engine()
  h.engine.start("market_gofer")
  h.now = 1240
  h.engine.complete_active("market", { xp = 6400 })  -- ready_at = 4840
  h.now = 4840                                        -- jump to expiry
  h.fire_all_due()
  eq(h.notes[1], "market_gofer", "notify fired for the ready mission")
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(#snap.cooling, 0, "no longer cooling")
end)

test("snapshot ranks ready missions by rate and can hide never-done", function()
  local h = make_engine()
  -- gofer completed once, measured -> has a rate; sausages never done.
  h.engine.start("market_gofer"); h.now = 1240
  h.engine.complete_active("market", { xp = 6400 })
  h.now = 4840; h.fire_all_due()                     -- gofer back to ready
  local hidden = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(#hidden.ready, 1, "only completed mission shown")
  eq(hidden.ready[1].key, "market_gofer")
  local shown = h.engine.snapshot({ travel_estimate = 0, show_never_done = true })
  eq(#shown.ready, 2, "never-done mission included when flag set")
end)

test("state persists across a fresh engine for the same character", function()
  local h = make_engine()
  h.engine.start("market_gofer"); h.now = 1240
  h.engine.complete_active("market", { xp = 6400 })
  -- New engine, same backend + character: cooldown should survive.
  local store = require("store").make(h.backend)
  local e2 = engine_mod.make({
    now = function() return 1240 end, set_timer = h.set_timer, clear_timer = h.clear_timer,
    store = store, notify = function() end, on_change = function() end,
  })
  e2.register({ key="market_gofer", family="market", label="Gofer", seed_xp=6400, cooldown=3600, cooldown_from="complete", variable_xp=false })
  e2.set_character("Wizard")
  local snap = e2.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(#snap.cooling, 1, "cooldown restored from storage")
end)

test("ready rows with equal rate sort deterministically by key", function()
  local h = make_engine()
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = true })
  eq(#snap.ready, 2, "both never-done missions shown")
  eq(snap.ready[1].key, "market_gofer", "lexicographically first key sorts first on rate tie")
  eq(snap.ready[2].key, "sausages")
end)

print(string.format("\n%d passed", passed))
