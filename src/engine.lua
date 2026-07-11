-- engine.lua — mission lifecycle core (host deps injected).
--
-- Owns: the definition registry, per-character runtime state, XP/rate math
-- (delegated to xp.lua), a single earliest-next-expiry timer (cooldowns.lua),
-- and persistence (store, injected). Families translate MUD lines into
-- start/complete_active/cancel_active calls; nothing here parses output.
local xp = require("xp")
local cooldowns = require("cooldowns")

local M = {}

local function new_state()
  return { count = 0, observed_xp = nil, est_time = nil, active_since = nil, resets = {}, data = nil }
end

function M.make(deps)
  local now = deps.now
  local store = deps.store
  local notify = deps.notify or function() end
  local on_change = deps.on_change or function() end
  local dedup_window = deps.dedup_window or 2

  local defs = {}                 -- key -> definition
  local missions = {}             -- key -> runtime state (current character)
  local character = nil
  local last_complete = {}        -- key -> timestamp, for dedup

  local sched                     -- forward declaration; built below

  local function state_for(key)
    if missions[key] == nil then missions[key] = new_state() end
    return missions[key]
  end

  local function persist()
    if character then store.save(character, missions) end
  end

  -- Earliest pending expiry across all missions, or nil.
  local function earliest_expiry()
    local best = nil
    for _, st in pairs(missions) do
      for _, ts in ipairs(st.resets) do
        if best == nil or ts < best then best = ts end
      end
    end
    return best
  end

  -- Remove every reset that has already expired; return the affected keys.
  local function sweep(t)
    local expired = {}
    for key, st in pairs(missions) do
      local kept = {}
      local had = false
      for _, ts in ipairs(st.resets) do
        if ts <= t then had = true else kept[#kept + 1] = ts end
      end
      if had then st.resets = kept; expired[#expired + 1] = key end
    end
    return expired
  end

  local function rearm()
    sched.arm(earliest_expiry())
  end

  local function on_wake()
    local expired = sweep(now())
    for _, key in ipairs(expired) do
      local def = defs[key]
      if def then notify(key, def, missions[key]) end
    end
    rearm()
    persist()
    on_change()
  end

  sched = cooldowns.make({
    now = now, set_timer = deps.set_timer, clear_timer = deps.clear_timer, on_wake = on_wake,
  })

  -- Find the most-recently-started active mission in a family.
  local function active_in(family)
    local best_key, best_since = nil, nil
    for key, st in pairs(missions) do
      local def = defs[key]
      if def and def.family == family and st.active_since ~= nil then
        if best_since == nil or st.active_since > best_since then
          best_key, best_since = key, st.active_since
        end
      end
    end
    return best_key
  end

  local function register(def) defs[def.key] = def end

  local function set_character(name)
    if type(name) ~= "string" or name == "" then return end
    -- Migrate anything accumulated before we knew the character.
    local pending_unknown = (character == nil) and missions or nil
    character = name
    missions = store.load(name)
    if pending_unknown then
      for key, st in pairs(pending_unknown) do
        if missions[key] == nil then missions[key] = st end
      end
    end
    rearm()
    persist()
    on_change()
  end

  local function start(key, data)
    if defs[key] == nil then return end
    local st = state_for(key)
    local t = now()
    -- One active mission per family: these Discworld jobs are held one at a
    -- time, so starting a new one clears any stale active flag left on a sibling
    -- (e.g. a completion whose award line we failed to parse). Prevents an
    -- orphaned "active" mission from lingering or resurfacing.
    local family = defs[key].family
    for k, s in pairs(missions) do
      if k ~= key and s.active_since ~= nil and defs[k] and defs[k].family == family then
        s.active_since = nil
      end
    end
    st.active_since = t
    if data ~= nil then st.data = data end
    if defs[key].cooldown_from == "start" then
      st.resets[#st.resets + 1] = t + defs[key].cooldown
      rearm()
    end
    persist(); on_change()
  end

  local function complete_active(family, opts)
    opts = opts or {}
    local key = active_in(family)
    if key == nil then return end
    local t = now()
    if last_complete[key] and (t - last_complete[key]) < dedup_window then return end
    last_complete[key] = t
    local st = missions[key]
    local def = defs[key]
    if st.active_since ~= nil then
      st.est_time = xp.update_time(st.est_time, t - st.active_since)
    end
    st.count = st.count + 1
    if type(opts.xp) == "number" then st.observed_xp = opts.xp end
    st.active_since = nil
    if def.cooldown_from ~= "start" then
      st.resets[#st.resets + 1] = t + def.cooldown
      rearm()
    end
    persist(); on_change()
  end

  local function cancel_active(family)
    local key = active_in(family)
    if key == nil then return end
    missions[key].active_since = nil
    persist(); on_change()
  end

  local function clear_cooldowns(key)
    if key ~= nil then
      if missions[key] then missions[key].resets = {} end
    else
      for _, st in pairs(missions) do st.resets = {} end
    end
    rearm(); persist(); on_change()
  end

  -- Build the view model. opts = { travel_estimate, show_never_done }.
  local function snapshot(opts)
    opts = opts or {}
    local travel = tonumber(opts.travel_estimate) or 0
    local show_never = opts.show_never_done ~= false
    local t = now()
    local snap = { character = character, active = nil, ready = {}, cooling = {} }

    -- Active band: every active mission, longest-running first. The game holds
    -- one active job per *family*, not one overall — a Werks job and a dead
    -- letter delivery can run side by side. nil (not an empty table) when
    -- nothing is active, so the panel bridge never sees an ambiguous {}.
    local actives = {}
    for key, st in pairs(missions) do
      if st.active_since ~= nil then
        -- `elapsed` is fresh for command rendering; `since` (absolute unix time)
        -- lets the panel tick the elapsed counter client-side, once per second,
        -- without a Lua push per tick — the same trick cooling rows use.
        actives[#actives + 1] = { key = key, label = (defs[key] and defs[key].label) or key,
                                  elapsed = t - st.active_since, since = st.active_since }
      end
    end
    if #actives > 0 then
      table.sort(actives, function(a, b)
        if a.since ~= b.since then return a.since < b.since end
        return a.key < b.key
      end)
      snap.active = actives
    end

    for key, def in pairs(defs) do
      local st = missions[key] or new_state()
      local eff = xp.effective(def, st)
      local rate = xp.rate(def, st, travel)
      local pending = st.resets
      if #pending > 0 then
        local ready_at = pending[1]
        for _, ts in ipairs(pending) do if ts < ready_at then ready_at = ts end end
        snap.cooling[#snap.cooling + 1] =
          { key = key, label = def.label, xp = eff, rate = rate, ready_at = ready_at, remaining = ready_at - t }
      elseif st.active_since == nil then
        local done = (st.count or 0) > 0
        if done or show_never then
          snap.ready[#snap.ready + 1] = { key = key, label = def.label, xp = eff, rate = rate }
        end
      end
    end

    table.sort(snap.ready, function(a, b)
      local ra, rb = a.rate or 0, b.rate or 0
      if ra ~= rb then return ra > rb end
      -- On a rate tie (e.g. nothing completed yet, so every rate is 0), fall back
      -- to effective XP so the highest-value missions surface first; then key for
      -- a stable, deterministic order.
      local xa, xb = a.xp or 0, b.xp or 0
      if xa ~= xb then return xa > xb end
      return a.key < b.key
    end)
    table.sort(snap.cooling, function(a, b)
      if a.remaining ~= b.remaining then return a.remaining < b.remaining end
      return a.key < b.key
    end)
    return snap
  end

  -- Clear the tracking flag on an active mission. With a key, clears exactly
  -- that mission (nil if it isn't active); with none, clears the most recently
  -- started one. Returns the cleared mission's label, or nil if nothing
  -- matched. User recovery for a mission stuck "active" after a completion
  -- line we failed to parse.
  local function clear_active(key)
    if key ~= nil then
      local st = missions[key]
      if st == nil or st.active_since == nil then return nil end
      st.active_since = nil
      persist(); on_change()
      return (defs[key] and defs[key].label) or key
    end
    local best_key, best_since = nil, nil
    for key, st in pairs(missions) do
      if st.active_since ~= nil and (best_since == nil or st.active_since > best_since) then
        best_key, best_since = key, st.active_since
      end
    end
    if best_key == nil then return nil end
    missions[best_key].active_since = nil
    persist(); on_change()
    return (defs[best_key] and defs[best_key].label) or best_key
  end

  -- Effective XP + XP/hour for a single registered mission, or nil for an
  -- unknown key. Used to annotate the job board without walking a full snapshot.
  local function mission_info(key, travel_estimate)
    local def = defs[key]
    if not def then return nil end
    local st = missions[key] or new_state()
    return { xp = xp.effective(def, st), rate = xp.rate(def, st, tonumber(travel_estimate) or 0) }
  end

  return {
    register = register,
    set_character = set_character,
    start = start,
    complete_active = complete_active,
    cancel_active = cancel_active,
    clear_cooldowns = clear_cooldowns,
    clear_active = clear_active,
    snapshot = snapshot,
    mission_info = mission_info,
  }
end

return M
