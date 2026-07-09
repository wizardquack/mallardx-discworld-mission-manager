-- store.lua — per-character persistence wrapper with defensive validation.
-- Backend is injected ({ get, set }) so tests run without Mallard's storage.
local M = {}

local function key_for(char)
  if char == nil or char == "" then char = "_unknown" end
  return "mission_state/" .. char
end

-- Coerce one persisted blob into a clean runtime-state table, or nil if unusable.
local function clean_entry(raw)
  if type(raw) ~= "table" then return nil end
  local out = { count = 0, observed_xp = nil, est_time = nil, active_since = nil, resets = {}, data = nil }
  if type(raw.count) == "number" and raw.count > 0 then out.count = math.floor(raw.count) end
  if type(raw.observed_xp) == "number" then out.observed_xp = raw.observed_xp end
  if type(raw.est_time) == "number" then out.est_time = raw.est_time end
  if type(raw.active_since) == "number" then out.active_since = raw.active_since end
  if type(raw.data) == "table" then out.data = raw.data end
  if type(raw.resets) == "table" then
    for _, v in ipairs(raw.resets) do
      if type(v) == "number" then out.resets[#out.resets + 1] = v end
    end
  end
  return out
end

function M.make(backend)
  local function load(char)
    local raw = backend.get(key_for(char))
    local out = {}
    if type(raw) ~= "table" then return out end
    for k, v in pairs(raw) do
      local cleaned = clean_entry(v)
      if cleaned ~= nil then out[k] = cleaned end
    end
    return out
  end

  local function save(char, missions)
    backend.set(key_for(char), missions)
  end

  return { load = load, save = save }
end

return M
