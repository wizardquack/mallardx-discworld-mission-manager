-- families/sausages.lua — Sam Slager sausage delivery (single mission, v1).
-- Plain/spiced and per-critter split deferred (the offer line names the critter
-- but not the tier). XP is variable and read from the award line.
local M = {}

function M.definitions()
  return {
    { key = "sausages", family = "sausages", label = "Sam Slager sausages",
      seed_xp = nil, cooldown = 3600, cooldown_from = "complete", variable_xp = true },
  }
end

local function to_num(s) return tonumber((tostring(s):gsub(",", ""))) end

function M.install(api)
  local engine = api.engine
  for _, d in ipairs(M.definitions()) do engine.register(d) end

  api.trigger([[^You have .* to deliver (\d+) fresh (.+) sausages to Sam Slager\.$]], function(m)
    engine.start("sausages", { amount = to_num(m[1]), critter = m[2] })
  end)

  -- No end anchor: the award line may append a reimbursement/collection clause.
  api.trigger([[^You have been awarded ([\d,]+) experience points for completing this order\.]], function(m)
    engine.complete_active("sausages", { xp = to_num(m[1]) })
  end)

  api.trigger([[^Sam Slager says to you: I'll have to take care of this one later\.$]], function()
    engine.cancel_active("sausages")
  end)
end

return M
