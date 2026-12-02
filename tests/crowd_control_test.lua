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
local function hassecret(...)
  for i = 1, select("#", ...) do if issecret(select(i, ...)) then return true end end
  return false
end

T.section("12.1.7 crowd control")
local effects, durations, flavor, durationCalls, nameCalls, schoolCalls
local function duration(restricted)
  return {
    HasSecretValues = function() return restricted end,
    GetTotalDuration = function() assert(not restricted); return 5 end,
    GetEndTime = function() assert(not restricted); return 105 end,
  }
end
local function reset()
  effects = {{locType = "STUN", spellID = 123, displayText = "Stunned", iconTexture = 456,
    startTime = 100, duration = 5, lockoutSchool = 0}}
  durations = {duration(false)}
  flavor, durationCalls, nameCalls, schoolCalls = "Retail", 0, 0, 0
end
reset()
local env = setmetatable({
  L = L, tinsert = table.insert, tconcat = table.concat,
  issecretvalue = issecret, hasanysecretvalues = hassecret,
  bit = {band = function(value, mask)
    assert(not issecret(value))
    return value == mask and value or 0
  end},
  M33kAuras = {IsRetail = function() return flavor == "Retail" end,
    IsForever = function() return flavor == "Forever" end},
  Private = {ExecEnv = {
    GetSpellName = function(id)
      nameCalls = nameCalls + 1
      return issecret(id) and secret or "Spell"
    end,
    GetSpellInfo = function(id)
      assert(not issecret(id), "Unexpected secret spell lookup")
      return "Spell", nil, 456
    end,
  }},
  C_LossOfControl = {
    GetActiveLossOfControlDataCount = function() return #effects end,
    GetActiveLossOfControlData = function(index) return effects[index] end,
    GetActiveLossOfControlDuration = function(unit, index)
      assert(unit == "player")
      durationCalls = durationCalls + 1
      return durations[index]
    end,
  },
  GetSchoolString = function(value)
    assert(not issecret(value))
    schoolCalls = schoolCalls + 1
    return "Fire"
  end,
}, {__index = _G})
local prototype = load("return {" .. section(read("M33kAuras/Prototypes.lua"),
  '  ["Crowd Controlled"] = {', '  ["Cast"] = {') .. "}", env)["Crowd Controlled"]
local construct = load(section(read("M33kAuras/GenericTrigger.lua"),
  "function TestForTriState", "function Private.EndEvent") .. "\nreturn ConstructFunction", env)
local function trigger(options)
  local fn = load(construct(prototype, options or {}), env)
  return function(state) return fn(state or {}, "LOSS_OF_CONTROL_UPDATE") end
end
local track, state = trigger(), {}
T.expect(track(state) and state.duration == 5 and state.expirationTime == 105
  and state.progressType == "timed", "readable native timing preserves timed progress")
T.expect(state.spellName == "Spell" and state.name == "Stunned" and state.icon == 456,
  "preserves separate spell/effect names and uses the supplied icon")
T.expect(durationCalls == 1 and nameCalls == 1, "queries the selected player's duration and spell name")
state.changed = false
T.expect(track(state) and not state.changed, "unchanged readable data does not force a refresh")
for key in pairs(effects[1]) do effects[1][key] = newproxy(secret) end
durations[1] = duration(true)
T.expect(track(state) and state.changed and state.progressType == "durationObject"
  and state.durationObject == durations[1] and state.duration == nil and state.expirationTime == nil,
  "secret timing replaces cached numeric progress with a native duration object")
T.expect(rawequal(state.icon, effects[1].iconTexture) and rawequal(state.name, effects[1].displayText)
  and rawequal(state.spellId, effects[1].spellID) and issecret(state.spellName),
  "forwards secret names, spell IDs, and icons without inspecting them")
T.expect(state.lockoutSchool == nil and schoolCalls == 0, "does not format secret interrupt schools")
for _, inverse in ipairs({false, true}) do
  T.expect(not trigger({use_controlType = true, controlType = "STUN", use_inverse = inverse})(),
    "secret type cannot satisfy either filter polarity")
end
T.expect(not trigger({use_inverse = true})(), "an unfiltered inverse knows that a secret effect is present")
effects[2] = {locType = "STUN", spellID = 123, displayText = "Stunned", iconTexture = 456,
  startTime = 100, duration = 5, lockoutSchool = 0}
durations[2] = duration(false)
T.expect(trigger({use_controlType = true, controlType = "STUN"})(),
  "a later readable match remains usable after an unknown effect")
reset()
effects[1].locType, effects[1].lockoutSchool = "SCHOOL_INTERRUPT", secret
local schoolFilter = {use_controlType = true, controlType = "SCHOOL_INTERRUPT",
  use_interruptSchool = true, interruptSchool = 4}
T.expect(not trigger(schoolFilter)(), "secret schools cannot pass school filters")
schoolFilter.use_inverse = true
T.expect(not trigger(schoolFilter)(), "secret schools cannot pass inverse school filters")
T.expect(trigger({use_controlType = true, controlType = "SCHOOL_INTERRUPT"})(),
  "readable type filtering works with a secret school when school filtering is off")
effects[1].lockoutSchool = 4
schoolFilter.use_inverse = false
T.expect(trigger(schoolFilter)(state) and state.interruptSchool == 4 and state.lockoutSchool == "Fire",
  "readable school masks and school text keep working")
schoolFilter.interruptSchool, schoolFilter.use_inverse = 8, true
T.expect(trigger(schoolFilter)(), "inverse works for a known school mismatch")
reset()
T.expect(track(state) and state.duration == 5 and state.expirationTime == 105
  and state.progressType == "timed", "readable timing resumes after restricted data")
durations[1] = nil
T.expect(track(state) and state.durationObject == nil and state.duration == nil,
  "a missing native timer clears previous progress")
for _, client in ipairs({"Classic", "Forever"}) do
  reset()
  flavor = client
  T.expect(track(state) and state.expirationTime == 105 and state.duration == 5,
    client .. " retains readable crowd-control progress")
  T.expect(durationCalls == (client == "Forever" and 1 or 0), client .. " uses its documented timing API")
end
effects = {}
T.expect(not track() and trigger({use_inverse = true})(), "no effects preserves ordinary inverse behavior")

T.finish()
