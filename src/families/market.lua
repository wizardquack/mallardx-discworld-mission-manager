-- families/market.lua — Ankh-Morpork Job Market writs (Mr Werks).
--
-- Start is latched from the outgoing "apply for <job>" command and confirmed by
-- the writ line. Completion/timeout/resign act on the family's active mission
-- (the award line does not name the job).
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

local function to_num(s) return tonumber((tostring(s):gsub(",", ""))) end

function M.install(api)
  local engine = api.engine
  local defs = M.definitions()
  local key_by_label = {}
  for _, d in ipairs(defs) do
    engine.register(d)
    key_by_label[d.label:lower()] = d.key
  end

  local latched = nil   -- key of the job we last applied for

  -- Latch the applied-for job from the outgoing command (case-insensitive).
  api.on_send([[^apply for (.+)$]], function(m)
    local name = (m[1] or ""):gsub("%s+$", ""):lower()
    latched = key_by_label[name] or latched
  end)

  -- Writ confirmation → start the latched job.
  api.trigger([[^Mr Werks hands you an official employment writ\.$]], function()
    if latched then engine.start(latched) end
  end)

  -- Award line → complete the active market mission.
  api.trigger([[^You have been awarded ([\d,]+) experience points for .*completing this job\.$]], function(m)
    engine.complete_active("market", { xp = to_num(m[1]) })
  end)

  -- Timeout / resignation → cancel the active market mission.
  api.trigger([[^The time has expired on your present job\.$]], function()
    engine.cancel_active("market")
  end)
  api.trigger([[^Mr Werks exclaims to you: Resigning your job!$]], function()
    engine.cancel_active("market")
  end)
end

return M
