-- cooldowns.lua — a single-timer "wake me at time T" scheduler (no host deps).
--
-- The engine keeps every mission's cooldown-expiry timestamp; this module owns
-- exactly one pending timer, armed for the *earliest* expiry. When it fires,
-- on_wake() lets the engine sweep expired missions and re-arm for the next one.
-- This is tt_dw's check_mission_timers loop: O(1) wake at the nearest deadline,
-- never one timer per mission.
local M = {}

-- deps = { now, set_timer, clear_timer, on_wake }
--   now()                    -> unix seconds
--   set_timer(delay, cb)     -> handle   (delay in seconds, cb called on elapse)
--   clear_timer(handle)
--   on_wake()                            (called when the armed timer fires)
function M.make(deps)
  local pending = nil

  local function cancel()
    if pending ~= nil then
      deps.clear_timer(pending)
      pending = nil
    end
  end

  -- Arm (or re-arm) the single timer for absolute timestamp `ts`. nil clears.
  local function arm(ts)
    cancel()
    if type(ts) ~= "number" then return end
    local delay = ts - deps.now()
    if delay < 0 then delay = 0 end
    pending = deps.set_timer(delay, function()
      pending = nil
      deps.on_wake()
    end)
  end

  return { arm = arm, cancel = cancel }
end

return M
