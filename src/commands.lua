-- commands.lua — /missions command surface. Render functions are pure (return
-- line arrays) so they unit-test without the host; install() wires them to
-- mud.command / mud.note via injected fns.
local format = require("format")

local M = {}

local function xp_str(n) return (type(n) == "number") and format.thousands(n) or "—" end

-- Pad by DISPLAY width (utf8 codepoints), not byte length. Labels and the
-- unknown-value em dash ("—") are multi-byte, so string.format("%-40s"/"%10s")
-- — which counts bytes — under-pads those cells and misaligns the columns.
local function disp_len(s) return utf8.len(s) or #s end
local function ljust(s, w)
  s = tostring(s)
  local pad = w - disp_len(s)
  return pad > 0 and (s .. string.rep(" ", pad)) or s
end
local function rjust(s, w)
  s = tostring(s)
  local pad = w - disp_len(s)
  return pad > 0 and (string.rep(" ", pad) .. s) or s
end

function M.render_help()
  return {
    "Discworld Mission Manager — commands (alias /mm):",
    "  /missions              Show this help",
    "  /missions help         Show this help",
    "  /missions list         Every mission ranked by XP/hour (ready + on cooldown)",
    "  /missions status       Your active mission and how long it's been running",
    "  /missions cancel       Clear a stuck 'active' mission (e.g. after a missed completion)",
    "  /missions reset <key>  Clear one mission's cooldown (key from the list, e.g. market_gofer)",
    "  /missions reset        Clear ALL cooldowns (run twice within 10s to confirm)",
  }
end

function M.render_list(snap)
  local lines = { "Ready:" }
  if #snap.ready == 0 then lines[#lines+1] = "  (none)" end
  for _, r in ipairs(snap.ready) do
    lines[#lines+1] = "  " .. ljust(r.label, 40) .. " " .. rjust(xp_str(r.xp), 10)
      .. " xp  " .. rjust(xp_str(r.rate), 10) .. " xp/hr"
  end
  lines[#lines+1] = "On cooldown:"
  if #snap.cooling == 0 then lines[#lines+1] = "  (none)" end
  for _, c in ipairs(snap.cooling) do
    lines[#lines+1] = "  " .. ljust(c.label, 40) .. " ready in " .. format.clock(c.remaining)
  end
  return lines
end

function M.render_status(snap)
  if not snap.active then return { "No active mission." } end
  return { string.format("Active: %s — running %s", snap.active.label, format.duration(snap.active.elapsed)) }
end

function M.install(api)
  local snapshot = api.snapshot
  local note = api.note
  local now = api.now or function() return 0 end
  local confirm_window = api.confirm_window or 10
  local confirm_armed_at = nil

  local function emit(lines) for _, l in ipairs(lines) do note(l) end end

  -- Shared handler so /missions and its /mm alias behave identically. Mallard
  -- invokes command callbacks with a LuaMatch object; the (already-trimmed)
  -- argument text is m.args, not a plain string.
  local function handle(m)
    local arg = ((m and m.args) or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if arg == "" or arg == "help" then
      emit(M.render_help())
    elseif arg == "list" then
      emit(M.render_list(snapshot()))
    elseif arg == "status" then
      emit(M.render_status(snapshot()))
    elseif arg == "cancel" then
      local label = api.clear_active and api.clear_active()
      if label then note("Cancelled active mission: " .. label)
      else note("No active mission to cancel.") end
    elseif arg == "reset" then
      -- Two-stage confirm for clearing everything.
      local t = now()
      if confirm_armed_at and (t - confirm_armed_at) <= confirm_window then
        confirm_armed_at = nil
        api.clear_cooldowns(nil)
        note("All cooldowns cleared.")
      else
        confirm_armed_at = t
        note("Clear ALL cooldowns? Run '/missions reset' again within " .. confirm_window .. "s to confirm.")
      end
    elseif arg:match("^reset%s+%S") then
      local key = arg:gsub("^reset%s+", "")
      api.clear_cooldowns(key)
      note("Cleared cooldown: " .. key)
    else
      emit(M.render_help())
    end
  end

  -- `/mm` is a native alias of `/missions` (Mallard registers it against the
  -- same command via the meta `aliases` field — a string or array of strings).
  api.command("missions", handle,
    { description = "Discworld mission cooldowns, XP, and rates. Run /missions for help.",
      usage = "missions [list|status|cancel|reset [key]|help]",
      aliases = "mm" })
end

return M
