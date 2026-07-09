-- format.lua — pure display helpers (no host deps).
local M = {}

-- 6400 -> "6,400"
function M.thousands(n)
  if type(n) ~= "number" then return tostring(n) end
  local s = tostring(math.floor(n))
  local rev = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  return (rev:gsub("^,", ""))
end

-- Zero-padded clock. MM:SS below an hour, HH:MM:SS at/above. Negatives clamp to 0.
function M.clock(secs)
  if type(secs) ~= "number" or secs < 0 then secs = 0 end
  secs = math.floor(secs)
  local h = math.floor(secs / 3600)
  local m = math.floor((secs % 3600) / 60)
  local s = secs % 60
  if h > 0 then return string.format("%02d:%02d:%02d", h, m, s) end
  return string.format("%02d:%02d", m, s)
end

-- Compact human duration: "12s", "2m 30s", "1h 5m".
function M.duration(secs)
  if type(secs) ~= "number" or secs < 0 then return "?" end
  secs = math.floor(secs)
  if secs < 60 then return secs .. "s" end
  local m = math.floor(secs / 60)
  local rs = secs % 60
  if m < 60 then return string.format("%dm %ds", m, rs) end
  local h = math.floor(m / 60)
  local rm = m % 60
  return string.format("%dh %dm", h, rm)
end

return M
