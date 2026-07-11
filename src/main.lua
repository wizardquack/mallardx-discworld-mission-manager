-- Discworld Mission Manager — entry point.
--
-- Wires the mission families to the lifecycle engine and the engine to the
-- panel + /missions commands. All host-specific glue (timers via mud.delay,
-- persistence via storage, character identity via gmcp char.info, expiry
-- notes/notifications) lives here; the engine and families stay pure.

local engine_mod = require("engine")
local store_mod  = require("store")
local panel_push = require("panel_push")
local commands   = require("commands")
local format     = require("format")

local market   = require("families.market")
local letters  = require("families.letters")
local sausages = require("families.sausages")

local panel = mud.panel("missions")

-- ---------------------------------------------------------------------
-- Settings snapshot (kept live via settings.on("change")).
-- ---------------------------------------------------------------------
local cfg = {
  travel_estimate      = tonumber(settings.get("travel_estimate")) or 120,
  notify_on_ready      = settings.get("notify_on_ready") == true,
  notify_min_rate      = tonumber(settings.get("notify_min_rate")) or 0,
  panel_show_ready     = settings.get("panel_show_ready") == true,
  panel_show_never_done = settings.get("panel_show_never_done") ~= false,
}

-- ---------------------------------------------------------------------
-- Panel push (change-gated). We rebuild the snapshot on every engine change.
-- ---------------------------------------------------------------------
local pusher = panel_push.new(function(s) panel:post("state", s) end)

-- Hoist forward-referenced locals so closures below capture them as upvalues.
local engine
local current_snapshot

-- Panel snapshot: honours the panel display settings. `show_ready` tells the
-- iframe whether to render the Ready section at all.
current_snapshot = function()
  local snap = engine.snapshot({ travel_estimate = cfg.travel_estimate, show_never_done = cfg.panel_show_never_done })
  snap.show_ready = cfg.panel_show_ready
  return snap
end

-- Full snapshot: the complete picture, independent of panel display settings.
-- Used by the /missions commands (which always show everything) and by the
-- cooldown-expiry notifier's rate lookup.
local function full_snapshot()
  return engine.snapshot({ travel_estimate = cfg.travel_estimate, show_never_done = true })
end

-- ---------------------------------------------------------------------
-- Host-dependency wiring for the engine.
-- ---------------------------------------------------------------------
local store = store_mod.make({
  get = function(k) return storage.get(k) end,
  set = function(k, v) storage.set(k, v) end,
})

-- mud.delay takes milliseconds and returns a handle with :disable().
local function set_timer(delay_seconds, cb)
  local ms = math.max(0, math.floor((delay_seconds or 0) * 1000))
  return mud.delay(ms, cb)
end
local function clear_timer(handle)
  if handle and handle.disable then handle:disable() end
end

-- Called by the engine for each mission that comes off cooldown.
local function notify_ready(key, def, st)
  local rate = 0
  do
    local snap = full_snapshot()
    for _, r in ipairs(snap.ready) do if r.key == key then rate = r.rate or 0 end end
  end
  if rate < cfg.notify_min_rate then return end
  local xp = require("xp").effective(def, st)
  local suffix = xp and (" — ~" .. format.thousands(xp) .. " xp") or ""
  mud.note(def.label .. " is available again" .. suffix, { fg = "green", bold = true })
  if cfg.notify_on_ready and ui and ui.notify then
    ui.notify("Mission ready", def.label .. suffix)
  end
end

local function on_change()
  -- Coalesce bursts (register+set_character on load) into one push per tick.
  pusher.push(current_snapshot())
end

engine = engine_mod.make({
  now = function() return os.time() end,
  set_timer = set_timer,
  clear_timer = clear_timer,
  store = store,
  notify = notify_ready,
  on_change = on_change,
})

-- ---------------------------------------------------------------------
-- Install families. trigger/on_send adapt mud.* to the family api shape.
-- ---------------------------------------------------------------------
local function trigger(pat, cb) mud.trigger(pat, cb) end
local function on_send(pat, cb) mud.on_send(pat, cb, { name = "mm-obs-" .. tostring(pat):sub(1, 12) }) end

market.install({
  trigger = trigger, on_send = on_send, engine = engine,
  replace = function(pat, fn) mud.replace(pat, fn) end,
  span = function(text, opts) return mud.span(text, opts) end,
  info = function(key) return engine.mission_info(key, cfg.travel_estimate) end,
})
letters.install({
  trigger = trigger, on_send = on_send, engine = engine,
  replace = function(pat, fn) mud.replace(pat, fn) end,
  span = function(text, opts) return mud.span(text, opts) end,
  info = function(key) return engine.mission_info(key, cfg.travel_estimate) end,
})
sausages.install({ trigger = trigger, engine = engine })

-- ---------------------------------------------------------------------
-- Commands.
-- ---------------------------------------------------------------------
commands.install({
  command = function(name, fn, meta) mud.command(name, fn, meta) end,
  note = function(t) mud.note(t) end,
  snapshot = full_snapshot,
  clear_cooldowns = function(key) engine.clear_cooldowns(key) end,
  clear_active = function(key) return engine.clear_active(key) end,
  now = function() return os.time() end,
  confirm_window = 10,
})

-- ---------------------------------------------------------------------
-- Character identity → per-character state. char.info.name is authoritative.
-- ---------------------------------------------------------------------
gmcp.on("char.info", function(_pkg, data)
  if type(data) == "table" and type(data.name) == "string" and data.name ~= "" then
    engine.set_character(data.name)
  end
end)

-- gmcp.on won't replay char.info to a plugin (re)loaded mid-session, and with
-- no character set persist() is a silent no-op — the whole session's state
-- would die with the plugin. Seed from the cached frame so a dev reload keeps
-- persisting without a re-login.
do
  local cached = gmcp.get("char.info.name")
  if type(cached) == "string" and cached ~= "" then
    engine.set_character(cached)
  end
end

-- ---------------------------------------------------------------------
-- Panel handshake + settings reactivity.
-- ---------------------------------------------------------------------
panel:on_message("ready", function() pusher.force(current_snapshot()) end)
panel:on_message("reset", function(data)
  if type(data) == "table" and type(data.key) == "string" then
    engine.clear_cooldowns(data.key)
  else
    engine.clear_cooldowns(nil)
  end
end)

settings.on("change", function(key, new, _old)
  if key == "travel_estimate" then cfg.travel_estimate = tonumber(new) or 120
  elseif key == "notify_on_ready" then cfg.notify_on_ready = new == true
  elseif key == "notify_min_rate" then cfg.notify_min_rate = tonumber(new) or 0
  elseif key == "panel_show_ready" then cfg.panel_show_ready = new == true
  elseif key == "panel_show_never_done" then cfg.panel_show_never_done = new ~= false end
  pusher.force(current_snapshot())
end)

-- Initial paint (before char.info arrives we show seeds under "_unknown").
on_change()
