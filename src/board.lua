-- board.lua — shared job-board enrichment. Linkify a leading job *code* and
-- append a vertically-aligned "(<xp>, <xp/hr>)" annotation. Used by the Werks
-- board (market) and the Dead Letter Office pigeonhole listing (letters).
local format = require("format")

local M = {}

-- Column at which the "(xp, xp/hr)" annotation starts, so annotations line up
-- across rows. Comfortably past the longest code+label we emit.
M.ANNOTATION_COL = 42

local function fmt_xp(n) return type(n) == "number" and format.thousands(n) or "—" end
local function disp_len(s) return utf8.len(s) or #s end

-- code: the clickable leading token, shown verbatim (e.g. "BA", "DLA").
-- send: command sent when the code is clicked (e.g. "apply for ba").
-- rest: the plain remainder shown after the code (e.g. ") Advertising Manager").
-- info: { xp = number|nil, rate = number } for the annotation, or nil to omit it.
-- Returns an ordered list of span descriptors { text, send? }.
function M.enrich_row(code, send, rest, info)
  local spans = {
    { text = code, send = send },   -- clickable code, default styling
    { text = rest },                -- plain remainder
  }
  if info then
    local pad = M.ANNOTATION_COL - (disp_len(code) + disp_len(rest))
    if pad < 1 then pad = 1 end
    spans[#spans + 1] = { text = string.rep(" ", pad)
      .. "(" .. fmt_xp(info.xp) .. " xp, " .. format.thousands(info.rate or 0) .. " xp/hr)" }
  end
  return spans
end

return M
