-- Verify 12.1.7 trigger compilation and action/strata consumers with restricted values.
local testsDir = arg[0]:match("^(.*)[/\\][^/\\]*$") or "."
package.path = testsDir .. "/?.lua;" .. package.path
local T = require("helpers")
local function read(path)
  local file = assert(io.open(T.repoRoot .. "/" .. path))
  local source = file:read("*a"):gsub("\r\n", "\n")
  file:close()
  return source
end
local function section(source, first, last)
  local from = assert(source:find(first, 1, true))
  return source:sub(from, assert(source:find(last, from, true)) - 1)
end
local function load(source, env)
  return setfenv(assert(loadstring(source)), env)()
end
local L = setmetatable({}, {__index = function(_, key) return key end})
-- Sentinels detect secret arithmetic and comparisons, not native widget taint.
local secret = newproxy(true)
for _, operation in ipairs({"__add", "__sub", "__lt", "__le", "__eq", "__tostring"}) do
  getmetatable(secret)[operation] = function() error("Inspected a secret value") end
end
local function issecret(value)
  return type(value) == "userdata" and getmetatable(value) == getmetatable(secret)
end
T.section("12.1.7 secret frame strata")
local selected, setStrata
local region = {id = "Test", EnableMouse = function() end, SetScript = function() end,
  GetFrameStrata = function() return selected end,
  SetFrameStrata = function(_, value) assert(not issecret(value)); setStrata = value end}
local strataEnv = {region = region, issecretvalue = issecret,
  M33kAuras = {PickDisplay = function() end}}
load(section(read("M33kAuras/RegionTypes/RegionPrototype.lua"),
  "  function region:ClickToPick()", "  local hideRegion;"), strataEnv)
for _, case in ipairs({{"TOOLTIP", "HIGH"}, {secret, "HIGH"}, {"MEDIUM", false}}) do
  selected, setStrata = case[1], false
  region:ClickToPick()
  T.expect(setStrata == case[2], "picking a region handles readable and secret strata")
end
region.GetFrameStrata, setStrata = nil, false
T.expect(pcall(region.ClickToPick, region) and not setStrata,
  "picking a region preserves the missing-API guard")
region.GetFrameStrata = function() return selected end
region.GetFrameLevel = function() return 1 end
local strata = {"Inherited", "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP"}
local frameStrata, moverStrata
local moverEnv = setmetatable({region = region, issecretvalue = issecret,
  OptionsPrivate = {Private = {frame_strata_types = strata}},
  frame = {SetFrameStrata = function(_, value) frameStrata = value end, SetFrameLevel = function() end},
  mover = {SetFrameStrata = function(_, value) moverStrata = value end, SetFrameLevel = function() end},
  tIndexOf = function(list, value)
    assert(not issecret(value), "Looked up secret strata")
    for i, item in ipairs(list) do if item == value then return i end end
  end,
}, {__index = _G})
local moverCode = section(read("M33kAurasOptions/OptionsFrames/MoverSizer.lua"),
  "    local regionStrata = region:GetFrameStrata()", "    local db = OptionsPrivate.savedVars.db")
for _, case in ipairs({{secret, "DIALOG"}, {"LOW", "MEDIUM"}, {"TOOLTIP", "TOOLTIP"}}) do
  selected = case[1]
  load(moverCode, moverEnv)
  T.expect(frameStrata == case[2] and moverStrata == case[2], "movers choose a readable editing stratum")
end
T.finish()
