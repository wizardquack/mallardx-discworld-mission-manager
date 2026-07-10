-- families/market.lua — Ankh-Morpork Job Market writs (Mr Werks).
--
-- Start is latched from the outgoing "apply for <job>" command and confirmed by
-- the writ line. Completion/timeout/resign act on the family's active mission
-- (the award line does not name the job).
--
-- Also enriches Mr Werks' job board: in each "BA) Advertising Manager" row the
-- code (BA) becomes a clickable that sends "apply for ba", plus a
-- vertically-aligned "(xp, xp/hr)" annotation.
local board = require("board")

local M = {}

-- label, seed xp. Order is display order; keys are derived from the label.
local JOBS = {
  { "Thirst Quencher", 1600 },
  { "Gofer", 6400 },
  { "Dog Walker", 16000 },
  { "Advertising Manager", 24000 },
  { "Delivery Lackey", 16800 },
  { "Street Fixer", 19200 },
  { "Sett Maker", 20480 },
  { "Textiles Fixer", 25200 },
  { "Delivery Runner", 57600 },
  { "Full-time Street Repairer", 59200 },
  { "Deliverer of Rare Items", 72000 },
  { "Deliverer of Foreign Goods", 152720 },
  { "Expert Street Maintenance Technician", 188000 },
}

local function key_for(label)
  return "market_" .. label:lower():gsub("[^%w]+", "_"):gsub("^_", ""):gsub("_$", "")
end

function M.definitions()
  local defs = {}
  for _, j in ipairs(JOBS) do
    local label = j[1]
    defs[#defs + 1] = {
      key = key_for(label), family = "market", label = label,
      seed_xp = j[2], cooldown = 3600, cooldown_from = "complete",
      variable_xp = false, apply_cmd = "apply for " .. label,
    }
  end
  return defs
end

-- Given a board code ("BA"), the job name, and its {xp, rate} info (or nil for
-- an unrecognised job), return span descriptors that linkify the code (clicking
-- sends "apply for <code>") and append the aligned annotation.
function M.enrich_board_row(code, name, info)
  return board.enrich_row(code, "apply for " .. code:lower(), ") " .. name, info)
end

local function to_num(s) return tonumber((tostring(s):gsub(",", ""))) end

function M.install(api)
  local engine = api.engine
  local defs = M.definitions()
  local key_by_label = {}
  for _, d in ipairs(defs) do
    engine.register(d)
    key_by_label[d.label:lower()] = d.key
  end

  local latched = nil     -- key of the job we last applied for
  local code_to_key = {}  -- board code (e.g. "mb") -> key, learned from the board

  -- Latch the applied-for job from the outgoing command (case-insensitive). The
  -- token may be a full job name ("delivery lackey") or a board code ("mb") —
  -- both `apply for delivery lackey` and `apply for mb` are valid Werks commands,
  -- and the clickable board links send the code form.
  api.on_send([[^apply for (.+)$]], function(m)
    local token = (m[1] or ""):gsub("%s+$", ""):lower()
    latched = key_by_label[token] or code_to_key[token] or latched
  end)

  -- Writ confirmation → start the latched job.
  api.trigger([[^Mr Werks hands you an official employment writ\.$]], function()
    if latched then engine.start(latched) end
  end)

  -- Thirst Quencher gives no writ; instead Mr Werks asks you to fetch a drink.
  -- Treat that request as the start confirmation.
  api.trigger([[^Mr Werks says to you.*: I'm thirsty!]], function()
    if latched then engine.start(latched) end
  end)

  -- Award line → complete the active market mission.
  -- No end anchor: delivery jobs append "  Report to Mr Werks to collect A$…".
  api.trigger([[^You have been awarded ([\d,]+) experience points for .*completing this job\.]], function(m)
    engine.complete_active("market", { xp = to_num(m[1]) })
  end)

  -- Timeout / resignation → cancel the active market mission.
  api.trigger([[^The time has expired on your present job\.$]], function()
    engine.cancel_active("market")
  end)
  api.trigger([[^Mr Werks exclaims to you: Resigning your job!$]], function()
    engine.cancel_active("market")
  end)

  -- Enrich the job board (needs the host's replace/span plus a per-mission
  -- xp/rate lookup). Guarded so unit tests that only wire trigger/on_send/engine
  -- are unaffected.
  if api.replace and api.span and api.info then
    api.replace([[^([BMH][A-Z])\) (.+)$]], function(m)
      local code, name = m[1], m[2]
      local key = key_by_label[name:lower()]
      -- Learn this board's code→job mapping so `apply for <code>` (what the
      -- clickable sends) latches the right job.
      if key then code_to_key[code:lower()] = key end
      local info = key and api.info(key) or nil
      local out
      for _, s in ipairs(M.enrich_board_row(code, name, info)) do
        local opts
        if s.send or s.fg then opts = { send = s.send, fg = s.fg } end
        local sp = api.span(s.text, opts)
        out = out and (out .. sp) or sp
      end
      return out
    end)
  end
end

return M
