package.path = "./src/?.lua;" .. package.path
local board = require("board")

local passed = 0
local function test(name, fn)
  local ok, err = pcall(fn)
  if ok then passed = passed + 1; print("PASS: " .. name)
  else print("FAIL: " .. name .. " — " .. tostring(err)); os.exit(1) end
end
local function eq(got, want, ctx)
  assert(got == want, (ctx or "value") .. ": expected " .. tostring(want) .. ", got " .. tostring(got))
end

test("enrich_row makes the code clickable and leaves the rest plain", function()
  local spans = board.enrich_row("BA", "apply for ba", ") Advertising Manager", { xp = 24000, rate = 0 })
  eq(spans[1].text, "BA", "code is shown verbatim")
  eq(spans[1].send, "apply for ba", "the code is the clickable")
  eq(spans[2].text, ") Advertising Manager", "the rest follows the code")
  eq(spans[2].send, nil, "the rest is not clickable")
  assert(spans[3].text:find("(24,000 xp, 0 xp/hr)", 1, true), "annotation shows xp and rate")
end)

test("annotations align across rows of different label lengths", function()
  -- Column of the "(" = code width + rest width + leading pad; constant per row.
  local function ann_col(spans)
    local lead = spans[3].text:match("^( *)")
    return #spans[1].text + #spans[2].text + #lead
  end
  local short = board.enrich_row("BB", "apply for bb", ") Gofer", { xp = 6400, rate = 0 })
  local long  = board.enrich_row("HB", "apply for hb", ") Expert Street Maintenance Technician", { xp = 188000, rate = 0 })
  eq(ann_col(short), ann_col(long), "annotation starts at the same column for every row")
  eq(ann_col(short), board.ANNOTATION_COL, "and at the configured annotation column")
end)

test("unknown xp renders as an em dash", function()
  local spans = board.enrich_row("HA", "x", ": y", { xp = nil, rate = 0 })
  assert(spans[3].text:find("(— xp, 0 xp/hr)", 1, true), "nil xp -> em dash")
end)

test("annotation is omitted when info is nil", function()
  local spans = board.enrich_row("ZZ", "apply for zz", ") Mystery", nil)
  eq(#spans, 2, "no annotation span")
  eq(spans[1].send, "apply for zz", "code still clickable")
end)

print(string.format("\n%d passed", passed))
