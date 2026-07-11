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
  h.engine.register({ key="market_gofer", family="market", label="Gofer", seed_xp=6400, cooldown=3600, cooldown_from="complete", variable_xp=false })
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

test("ready ties break by effective XP (highest value first)", function()
  local h = make_engine()  -- registers market_gofer (6400) and sausages (unknown XP)
  h.engine.register({ key="market_low",  family="market", label="Low",  seed_xp=1600,   cooldown=3600, cooldown_from="complete", variable_xp=false })
  h.engine.register({ key="market_high", family="market", label="High", seed_xp=188000, cooldown=3600, cooldown_from="complete", variable_xp=false })
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = true })
  -- nothing completed → every rate is 0 → the tie breaks by effective XP.
  eq(snap.ready[1].key, "market_high", "highest-XP mission leads on a rate tie")
  eq(snap.ready[#snap.ready].key, "sausages", "unknown-XP mission sorts last")
end)

test("ready ties with equal XP fall back to deterministic key order", function()
  local h = make_engine()
  h.engine.register({ key="market_bbb", family="market", label="Bbb", seed_xp=5000, cooldown=3600, cooldown_from="complete", variable_xp=false })
  h.engine.register({ key="market_aaa", family="market", label="Aaa", seed_xp=5000, cooldown=3600, cooldown_from="complete", variable_xp=false })
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = true })
  local ai, bi
  for i, r in ipairs(snap.ready) do
    if r.key == "market_aaa" then ai = i elseif r.key == "market_bbb" then bi = i end
  end
  assert(ai and bi and ai < bi, "equal-rate, equal-XP ties order by key (aaa before bbb)")
end)

test("starting a job clears only a same-family stale active (one job at a time)", function()
  local h = make_engine()  -- registers market_gofer (market) and sausages (sausages)
  h.engine.register({ key = "market_courier", family = "market", label = "Courier",
                      seed_xp = 5000, cooldown = 3600, cooldown_from = "complete", variable_xp = false })
  h.now = 1000; h.engine.start("sausages")        -- active in another family
  h.now = 1010; h.engine.start("market_gofer")    -- an orphaned market active (completion missed)
  h.now = 1020; h.engine.start("market_courier")  -- applying for a new market job
  local ms = h.data["mission_state/Wizard"]
  eq(ms.market_gofer.active_since, nil, "stale same-family active is cleared")
  assert(ms.market_courier.active_since ~= nil, "the newly started job is active")
  assert(ms.sausages.active_since ~= nil, "a different family's active is preserved")
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(#snap.active, 2, "both families' actives visible, the orphan is not")
  eq(snap.active[1].key, "sausages", "longest-running first")
  eq(snap.active[2].key, "market_courier", "the current market job, not the orphan")
end)

test("two families active concurrently both appear; completing one leaves the other", function()
  local h = make_engine()
  h.now = 1000; h.engine.start("sausages")
  h.now = 1050; h.engine.start("market_gofer")
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(#snap.active, 2, "both actives in the band")
  eq(snap.active[1].key, "sausages", "sorted longest-running first")
  eq(snap.active[2].key, "market_gofer")
  h.now = 1240
  h.engine.complete_active("market", { xp = 6400 })
  snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(#snap.active, 1, "the completed family's active is gone")
  eq(snap.active[1].key, "sausages", "the other family is untouched")
end)

test("snapshot active band carries absolute 'since' plus elapsed", function()
  local h = make_engine()
  h.engine.start("market_gofer")   -- active_since = now() = 1000
  h.now = 1075                       -- 75s later
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  assert(snap.active and snap.active[1], "active mission present")
  eq(snap.active[1].since, 1000, "absolute start timestamp for client-side ticking")
  eq(snap.active[1].elapsed, 75, "elapsed computed at snapshot time")
end)

test("clear_active clears the most-recent active and returns its label", function()
  local h = make_engine()
  h.now = 1000; h.engine.start("market_gofer")
  local label = h.engine.clear_active()
  eq(label, "Gofer", "returns the cleared mission's label")
  eq(h.data["mission_state/Wizard"].market_gofer.active_since, nil, "active flag cleared")
  local snap = h.engine.snapshot({ travel_estimate = 0, show_never_done = false })
  eq(snap.active, nil, "no active mission after clear")
  eq(h.engine.clear_active(), nil, "nil when nothing is active")
end)

test("clear_active with a key clears exactly that mission", function()
  local h = make_engine()
  h.now = 1000; h.engine.start("sausages")
  h.now = 1050; h.engine.start("market_gofer")
  eq(h.engine.clear_active("nonexistent"), nil, "unknown key clears nothing")
  eq(h.engine.clear_active("sausages"), "Sam Slager sausages", "returns the cleared label")
  local ms = h.data["mission_state/Wizard"]
  eq(ms.sausages.active_since, nil, "targeted mission cleared")
  assert(ms.market_gofer.active_since ~= nil, "the other active is untouched")
end)

test("mission_info returns effective XP and rate for a key, nil for unknown", function()
  local h = make_engine()  -- registers market_gofer (seed 6400), never completed
  local info = h.engine.mission_info("market_gofer", 0)
  eq(info.xp, 6400, "seed XP for a never-completed mission")
  eq(info.rate, 0, "rate is 0 without a measured completion time")
  eq(h.engine.mission_info("nonexistent", 0), nil, "nil for an unknown key")
end)

print(string.format("\n%d passed", passed))
