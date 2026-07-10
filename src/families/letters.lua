-- families/letters.lua — Dead Letter Office (Frank's pigeonholes).
--
-- Start is latched from the outgoing "offer to deliver DL<X>" command and
-- confirmed by Frank's hand-over line. Completion acts on the active letter
-- (the award line carries the real XP, which for DLI/difficult letters is the
-- only source). A late difficult letter yields no award line and is not
-- recorded — accepted v1 miss.
local M = {}

-- id letter, label, seed xp, variable?
local LETTERS = {
  { "A", "Close by; smudged address",       12800, false },
  { "B", "Close by; terrible handwriting",  25600, false },
  { "C", "Close by; vague address",         24128, false },
  { "D", "Close by; only the city",         47823, false },
  { "E", "Far away; smudged address",       25600, false },
  { "F", "Far away; terrible handwriting",  27456, false },
  { "G", "Far away; vague address",         33440, false },
  { "H", "Far away; only the city",         50064, false },
  { "I", "Difficult customer",              40000, true  },
}

function M.definitions()
  local defs = {}
  for _, l in ipairs(LETTERS) do
    local id = l[1]
    defs[#defs + 1] = {
      key = "letter_" .. id:lower(), family = "letters", label = "DL" .. id .. " — " .. l[2],
      seed_xp = l[3], cooldown = 3600, cooldown_from = "complete",
      variable_xp = l[4], apply_cmd = "offer to deliver DL" .. id,
    }
  end
  return defs
end

local function to_num(s) return tonumber((tostring(s):gsub(",", ""))) end

function M.install(api)
  local engine = api.engine
  for _, d in ipairs(M.definitions()) do engine.register(d) end

  local latched = nil

  api.on_send([[^offer to deliver DL([A-Ia-i])$]], function(m)
    if m[1] then latched = "letter_" .. m[1]:lower() end
  end)

  api.trigger([[^Frank grabs a .* letter .* hands it to you\.$]], function()
    if latched then engine.start(latched) end
  end)

  -- No end anchor: the award line may append a reimbursement/collection clause.
  api.trigger([[^You have been awarded ([\d,]+) experience points for delivering this letter\.]], function(m)
    engine.complete_active("letters", { xp = to_num(m[1]) })
  end)

  api.trigger([[^You offer to give a .* letter to Frank\.$]], function()
    engine.cancel_active("letters")
  end)
end

return M
