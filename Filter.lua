-- Pure helpers, no WoW API: tested by test_filter.lua.
local _, ns = ...

-- Words that mark an update notice; editable in the window (Startup messages > Edit), these are the defaults.
ns.UPDATE_WORDS = { "update", "new version", "outdated", "what's new", "changelog", "actualiz", "nueva versi" }

-- words: the list to use, or nil for the defaults.
function ns.isUpdate(msg, words)
  local s = tostring(msg):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):lower()
  for _, w in ipairs(words or ns.UPDATE_WORDS) do
    if s:find(w, 1, true) then return true end
  end
  return false
end

-- Service ads, bought or sold (English and Spanish). Each type has its own switch in the window, and its
-- words can be edited there (Edit button); these are the defaults.
ns.AD_TYPES = {
  { key = "portals", label = "Portals", words = { "portal", "port" } },
  { key = "water", label = "Water", words = { "water", "agua" } },
  { key = "lockpick", label = "Lockpicking", words = { "lockpick", "lock pick", "ganz" } },
  { key = "enchant", label = "Enchanting", words = { "enchant", "ench", "encanta" } },
  { key = "custom", label = "Custom", words = {} },
}

-- A word matches at the start of any word in the message, any case: "port" matches "ports" and "portales"
-- but not "report".
local function hasWord(s, word)
  local i = 1
  while true do
    local a, b = s:find(word, i, true)
    if not a then return false end
    if a == 1 or not s:sub(a - 1, a - 1):find("%w") or not word:find("^%w") then return true end
    i = a + 1
  end
end

-- The key of the first enabled ad type the message matches, or nil.
-- enabled: { [key] = true }; words: { [key] = { "word", ... } }, a type without a list uses its defaults.
function ns.adType(msg, enabled, words)
  local s = tostring(msg):lower()
  for _, t in ipairs(ns.AD_TYPES) do
    if enabled[t.key] then
      for _, w in ipairs(words and words[t.key] or t.words) do
        if hasWord(s, w) then return t.key end
      end
    end
  end
end

-- True when the call stack comes from a third-party addon, not from a chat
-- event (player chat, system messages) and not from ShutUp itself.
function ns.fromAddon(stack)
  if stack:find("MessageEventHandler", 1, true) or stack:find("ChatFrame_OnEvent", 1, true) then
    return false
  end
  for name in stack:gmatch("[Aa]dd[Oo]ns[/\\]([^/\\]+)") do
    if name ~= "!ShutUp" and not name:find("^Blizzard_") then return true end
  end
  return false
end
