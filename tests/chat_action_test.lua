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
T.section("12.1.7 chat actions")
local sent, instance = {}, false
local chatEnv = setmetatable({Private = {}, L = L,
  IsInInstance = function() return instance end,
  SendChatMessage = function(message, kind) sent[#sent + 1] = {message, kind} end,
}, {__index = _G})
load(section(read("M33kAuras/M33kAuras.lua"),
  "function Private.HandleChatAction", "local function actionGlowStop"), chatEnv)
for _, when in ipairs({"start", "finish"}) do
  for _, kind in ipairs({"SAY", "YELL", "EMOTE", "PARTY", "RAID", "GUILD"}) do
    for _, inside in ipairs({false, true}) do
      instance, sent = inside, {}
      chatEnv.Private.HandleChatAction(kind, "Test", nil, nil, nil, nil, nil, nil, nil, nil, when)
      local allowed = inside or (kind ~= "SAY" and kind ~= "YELL" and kind ~= "EMOTE")
      T.expect(#sent == (allowed and 1 or 0), when .. ": " .. kind .. " follows instance restrictions")
    end
  end
end
local restrictedChannel = load(section(read("M33kAurasOptions/ActionOptions.lua"),
  "local RestrictedChannelCheck", "--- @type number?") .. "\nreturn RestrictedChannelCheck", {})
T.expect(restrictedChannel({message_type = "EMOTE"}) and not restrictedChannel({message_type = "PARTY"}),
  "the options notice covers emotes without flagging party chat")

T.finish()
