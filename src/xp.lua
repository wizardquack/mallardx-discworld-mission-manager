-- xp.lua — pure XP resolution / rate / EWMA-time math (no host deps).
local M = {}

-- Base XP for a mission: observed once completed, else the seed (variable
-- missions have no meaningful seed, so they stay unknown until observed).
local function base_xp(def, st)
  if st.count and st.count > 0 and type(st.observed_xp) == "number" then
    return st.observed_xp
  end
  if def.variable_xp then return nil end
  return def.seed_xp
end

-- Effective XP applies tt_dw-style halving: each pending cooldown (a stacked
-- repeat of the same job) halves the next reward. 0 pending -> full.
function M.effective(def, st)
  local base = base_xp(def, st)
  if type(base) ~= "number" then return nil end
  local pending = #(st.resets or {})
  return math.floor(base / (2 ^ pending))
end

-- XP earned per cooldown window, given measured completion time + flat travel.
function M.rate(def, st, travel_estimate)
  local eff = M.effective(def, st)
  if type(eff) ~= "number" then return 0 end
  local t = st.est_time
  if type(t) ~= "number" or t <= 0 then return 0 end
  local total = t + (tonumber(travel_estimate) or 0)
  if total <= 0 then return 0 end
  return math.floor(eff / total * def.cooldown)
end

-- Exponential moving average of completion duration, weighted toward recent.
function M.update_time(old_est, sample)
  if type(sample) ~= "number" then return old_est end
  if type(old_est) ~= "number" then return sample end
  return math.floor(old_est * 0.7 + sample * 0.3)
end

return M
