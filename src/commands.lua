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

function M.render_summary(snap)
  local lines = {}
  lines[#lines+1] = string.format("Missions: %d ready · %d cooling%s",
    #snap.ready, #snap.cooling, snap.active and " · 1 active" or "")
  if snap.active then
    lines[#lines+1] = string.format("  Active: %s (%s)", snap.active.label, format.duration(snap.active.elapsed))
  end
  for i = 1, math.min(3, #snap.ready) do
    local r = snap.ready[i]
    lines[#lines+1] = string.format("  %s — %s xp · %s xp/hr", r.label, xp_str(r.xp), xp_str(r.rate))
  end
  return lines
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

  api.command("missions", function(m)
    -- Mallard invokes command callbacks with a LuaMatch object; the argument
    -- text (already trimmed) is m.args, not a plain string.
    local arg = ((m and m.args) or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if arg == "" then
      emit(M.render_summary(snapshot()))
    elseif arg == "list" then
      emit(M.render_list(snapshot()))
    elseif arg == "status" then
      emit(M.render_status(snapshot()))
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
      note("Usage: /missions [list|status|reset [key]]")
    end
  end, { description = "Show Discworld mission cooldowns, XP, and rates.", usage = "missions [list|status|reset [key]]" })
end

return M
