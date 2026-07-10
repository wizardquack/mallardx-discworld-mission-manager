-- families/letters.lua — Dead Letter Office (Frank's pigeonholes).
--
-- Start is latched from the outgoing "offer to deliver DL<X>" command and
-- confirmed by Frank's hand-over line. Completion acts on the active letter
-- (the award line carries the real XP, which for DLI/difficult letters is the
-- only source). A late difficult letter yields no award line and is not
-- recorded — accepted v1 miss.
--
-- Also enriches the `check pigeonholes` listing: in each "DLA: Close by; …" row
-- the code (DLA) becomes a clickable that sends "offer to deliver DLA", plus a
-- vertically-aligned "(xp, xp/hr)" annotation.
local board = require("board")

local M = {}

-- Map a pigeonhole code ("DLA") to its mission key ("letter_a").
local function key_for_code(code) return "letter_" .. code:sub(3):lower() end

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

-- Given a pigeonhole code ("DLA"), the description, and its {xp, rate} info (or
-- nil), return span descriptors that linkify the code (clicking sends "offer to
-- deliver <code>") and append the aligned annotation.
function M.enrich_pigeonhole_row(code, desc, info)
  return board.enrich_row(code, "offer to deliver " .. code, ": " .. desc, info)
end

local function to_num(s) return tonumber((tostring(s):gsub(",", ""))) end

function M.install(api)
  local engine = api.engine
  for _, d in ipairs(M.definitions()) do engine.register(d) end

  local latched = nil

  -- Accept both "offer to deliver DLA" (what the clickable sends) and a
  -- manually-typed lowercase "offer to deliver dla" — Discworld commands are
  -- case-insensitive. Capture the whole code and normalise it.
  api.on_send([[^offer to deliver (.+)$]], function(m)
    local id = (m[1] or ""):gsub("%s+$", ""):lower():match("^dl([a-i])$")
    if id then latched = "letter_" .. id end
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

  -- Enrich the `check pigeonholes` listing. Guarded so unit tests that only wire
  -- trigger/on_send/engine are unaffected. The start-latch above already parses
  -- the clicked "offer to deliver <code>", so no code→key map is needed here.
  if api.replace and api.span and api.info then
    api.replace([[^(DL[A-I]): (.+)$]], function(m)
      local code, desc = m[1], m[2]
      local info = api.info(key_for_code(code))
      local out
      for _, s in ipairs(M.enrich_pigeonhole_row(code, desc, info)) do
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
