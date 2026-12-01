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

-- The /missions help page, as a spec for help.lua's shared renderer (kept
-- pure so it unit-tests without the host).
function M.help_spec()
  return {
    cmd = "missions", aliases = { "mm" },
    summary = "Discworld mission cooldowns, XP, and rates",
    rows = {
      { "missions list",         "every mission ranked by XP/hour (active, ready, on cooldown)" },
      { "missions status",       "your active missions and how long each has been running" },
      { "missions cancel [job]", "clear a stuck 'active' mission (name a job when several are)" },
      { "missions reset <job>",  "clear one mission's cooldown, e.g. reset gofer" },
      { "missions reset",        "clear ALL cooldowns (run twice within 10s to confirm)" },
      { "missions help",         "show this help" },
    },
    notes = {
      { { "<job>", "arg" }, " is any part of the name as the list shows it, or an exact key" },
    },
    examples = { "missions list", "missions status" },
  }
end

function M.render_list(snap)
  local lines = {}
  for _, a in ipairs(snap.active or {}) do
    if #lines == 0 then lines[1] = "Active:" end
    lines[#lines+1] = "  " .. ljust(a.label, 40) .. " running " .. format.duration(a.elapsed)
  end
  lines[#lines+1] = "Ready:"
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
  local actives = snap.active or {}
  if #actives == 0 then return { "No active mission." } end
  local lines = {}
  for _, a in ipairs(actives) do
    lines[#lines+1] = string.format("Active: %s — running %s", a.label, format.duration(a.elapsed))
  end
  return lines
end

-- Resolve a user-typed token against candidate rows ({key=..., label=...}).
-- An exact key always wins; otherwise a case-insensitive substring of the key
-- or label. Returns the single match, or nil plus every match (empty or >1) so
-- the caller can list the ambiguity. Lets users type what /missions list shows
-- ("lackey", "dlc") instead of internal keys, which are too long to display.
function M.resolve(token, rows)
  for _, r in ipairs(rows) do if r.key == token then return r end end
  local needle = token:lower()
  local hits = {}
  for _, r in ipairs(rows) do
    if r.key:lower():find(needle, 1, true) or r.label:lower():find(needle, 1, true) then
      hits[#hits + 1] = r
    end
  end
  if #hits == 1 then return hits[1] end
  return nil, hits
end

function M.install(api)
  local snapshot = api.snapshot
  local note = api.note
  local now = api.now or function() return 0 end
  local confirm_window = api.confirm_window or 10
  local confirm_armed_at = nil

  local function emit(lines) for _, l in ipairs(lines) do note(l) end end
  local prefix = api.prefix or function() return require("help").prefix() end
  local show_help = api.help or function(spec) require("help").render(spec) end

  local function note_candidates(intro, cmd, rows)
    note(intro)
    for _, r in ipairs(rows) do
      note("  " .. prefix() .. "missions " .. cmd .. " " .. r.key .. "   (" .. r.label .. ")")
    end
  end

  -- Shared handler so /missions and its /mm alias behave identically. Mallard
  -- invokes command callbacks with a LuaMatch object; the (already-trimmed)
  -- argument text is m.args, not a plain string.
  local function handle(m)
    local arg = ((m and m.args) or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if arg == "" or arg == "help" then
      show_help(M.help_spec())
    elseif arg == "list" then
      emit(M.render_list(snapshot()))
    elseif arg == "status" then
      emit(M.render_status(snapshot()))
    elseif arg == "cancel" or arg:match("^cancel%s+%S") then
      local token = arg:match("^cancel%s+(.+)$")
      local actives = snapshot().active or {}
      local target
      if token then
        local hit, hits = M.resolve(token, actives)
        if hit == nil then
          if hits and #hits > 1 then
            note_candidates("'" .. token .. "' matches several active missions:", "cancel", hits)
          else
            note("No active mission matches '" .. token .. "'.")
          end
          return
        end
        target = hit
      elseif #actives > 1 then
        -- Bare cancel is only unambiguous with a single active mission; with
        -- several (one per family is possible) the user must name one.
        note_candidates("Several missions are active — pick one (part of the name works):",
                        "cancel", actives)
        return
      else
        target = actives[1]
      end
      local label = target and api.clear_active and api.clear_active(target.key)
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
        note("Clear ALL cooldowns? Run '" .. prefix() .. "missions reset' again within " .. confirm_window .. "s to confirm.")
      end
    elseif arg:match("^reset%s+%S") then
      local token = arg:gsub("^reset%s+", "")
      -- Candidates come from every band (a cooldown_from="start" mission can be
      -- active AND cooling at once — dedupe by key).
      local snap = snapshot()
      local rows, seen = {}, {}
      for _, band in ipairs({ snap.active or {}, snap.ready or {}, snap.cooling or {} }) do
        for _, r in ipairs(band) do
          if not seen[r.key] then seen[r.key] = true; rows[#rows + 1] = r end
        end
      end
      local hit, hits = M.resolve(token, rows)
      if hit then
        api.clear_cooldowns(hit.key)
        note("Cleared cooldown: " .. hit.label)
      elseif hits and #hits > 1 then
        note_candidates("'" .. token .. "' matches several missions:", "reset", hits)
      else
        note("No mission matches '" .. token .. "'.")
      end
    else
      note("Unknown subcommand '" .. arg .. "' — try " .. prefix() .. "missions help.")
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
