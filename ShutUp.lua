-- ShutUp: silences addon startup messages in chat, keeps them in lists, and hides chosen minimap buttons.
-- The window uses the same flat dark style as TUF, or Blizzard's own look when TUF is missing or disabled.
-- /shutup or the minimap button opens it.

local addonName, ns = ...
local L = ns.L

-- Saved settings (SavedVariables ShutUpDB): pos {point, x, y}, minimap angle, hidden {[buttonName] = true}.
-- Replaced by the saved table on ADDON_LOADED.
-- allowed {[message] = true}: lines let through by right-click; updateWords: nil uses the defaults (Filter.lua).
local DEFAULTS = { silence = true, updatesInChat = false, startupSeconds = 30, muteAds = false, adsOpen = false,
  ads = { portals = true, water = true, lockpick = true, enchant = true, custom = true }, adWords = {}, minimap = 225, hidden = {}, allowed = {} }
local db = DEFAULTS
local startup = true -- silencing window: load until db.startupSeconds after the first PLAYER_ENTERING_WORLD
local silencedList = {} -- messages dropped this session
local ICON = "Interface\\Icons\\Spell_Shadow_ImpPhaseShift"
local refresh -- redraws the window when open; set below

-- Chat filter ---------------------------------------------------------------------------------------------------
-- The folder is named !ShutUp so it loads before other addons and wraps the chat frames before they print.

-- Secret values (arena chat, combat): never read, never filtered.
local function secret(v) return issecretvalue and issecretvalue(v) end

local function shouldDrop(msg)
  if type(msg) ~= "string" or secret(msg) or db.allowed[msg] then return false end
  -- Update notices come any time (MoveAny, AtlasLoot answer a group member's newer version); the rest only at startup.
  local update = ns.isUpdate(msg, db.updateWords)
  if not startup and not update then return false end
  -- ponytail: debugstack per message during the startup window, then only for update-looking lines
  if not ns.fromAddon(debugstack(2)) then return false end
  local drop = db.silence and not (db.updatesInChat and update)
  if drop then silencedList[#silencedList + 1] = msg end
  if refresh then refresh() end
  return drop
end

-- Silenced lines are printed, then removed at once. Never replace AddMessage on the frame: a field an addon wrote
-- stays tainted even after the original method is put back, and every chat line then runs tainted ("attempted to
-- iterate a table that cannot be accessed while tainted" in battlegrounds). hooksecurefunc does not taint it.
for i = 1, NUM_CHAT_WINDOWS do
  hooksecurefunc(_G["ChatFrame" .. i], "AddMessage", function(self, msg)
    if not shouldDrop(msg) then return end
    local function hit(text) return type(text) == "string" and not secret(text) and text:find(msg, 1, true) ~= nil end
    -- Remove only the line just added (the newest), not earlier lines with the same text. The predicate's order
    -- (newest or oldest first) isn't documented, so the first pass finds it: it counts the matches and keeps the
    -- first text it sees, compared with the newest and oldest lines. If they can't tell it apart, remove them all.
    local n, first = 0, nil
    self:RemoveMessagesByPredicate(function(text)
      if first == nil then first = (type(text) == "string" and not secret(text)) and text or false end
      if hit(text) then n = n + 1 end
      return false
    end)
    local newest, oldest = self:GetMessageInfo(self:GetNumMessages()), self:GetMessageInfo(1)
    local known = first and type(newest) == "string" and type(oldest) == "string" and not secret(newest)
      and not secret(oldest) and newest ~= oldest and (first == newest or first == oldest)
    local k = not known and 0 or first == newest and 1 or n
    local i = 0
    self:RemoveMessagesByPredicate(function(text)
      if not hit(text) then return false end
      i = i + 1
      return k == 0 or i == k
    end)
  end)
end

-- Service ads (portals, water, lockpicking, enchanting) in say, yell and channels (trade, general, LFG) -----------------------------

local function adFilter(_, _, msg)
  if secret(msg) then return false end
  return db.muteAds and ns.adType(msg, db.ads, db.adWords) ~= nil
end
-- Chat filters: { event, function }. Registered only outside instances (see setFilters).
local filters = {}
for _, event in ipairs({ "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_CHANNEL" }) do
  filters[#filters + 1] = { event, adFilter }
end

-- An addon filter taints the chat event handler, and in instances (battlegrounds, arenas, dungeons) Blizzard's
-- chat code then iterates restricted tables: "attempted to iterate a table that cannot be accessed while tainted"
-- on every chat line. So the filters are off inside instances and back on outside.
local filtersOn = false
local function setFilters(on)
  if on == filtersOn then return end
  filtersOn = on
  for _, f in ipairs(filters) do
    if on then ChatFrame_AddMessageEventFilter(f[1], f[2]) else ChatFrame_RemoveMessageEventFilter(f[1], f[2]) end
  end
end

-- Minimap buttons -----------------------------------------------------------------------------------------------

local mini -- our own button, never hidden
local BLIZZARD = {
  GameTimeFrame = true, TimeManagerClockButton = true, LFGMinimapFrame = true,
  QueueStatusMinimapButton = true, MinimapBackdrop = true,
}
local ours, hooked = {}, {} -- buttons ShutUp hid; buttons with a Show hook

-- Buttons made with LibDBIcon (most addons) are hidden through the library and the addon's own "hide minimap
-- icon" setting (button.db.hide), wherever they sit: Leatrix Plus moves them into its button bag and skips the
-- hidden ones. Looked up on use, since the library loads with the addons after ShutUp.
local function ldbIcon() return LibStub and LibStub("LibDBIcon-1.0", true) end

-- Plain minimap children that are not LibDBIcon buttons: the ones shown now plus the ones ShutUp hid.
local function plainButtons()
  local list = {}
  for _, parent in ipairs({ Minimap, MinimapBackdrop }) do
    for _, f in ipairs({ parent:GetChildren() }) do
      local name = f:GetName()
      if f ~= mini and name and f:IsObjectType("Button") and not BLIZZARD[name]
        and not name:lower():find("^minimap") and not name:find("^LibDBIcon")
        and (f:IsShown() or ours[f]) then
        list[#list + 1] = f
      end
    end
  end
  return list
end

-- Every addon button as { name, ldb }: LibDBIcon ones (hidden included) and plain ones.
local function buttons()
  local list = {}
  local lib = ldbIcon()
  if lib then
    for _, name in ipairs(lib:GetButtonList()) do list[#list + 1] = { name = name, ldb = true } end
  end
  for _, f in ipairs(plainButtons()) do list[#list + 1] = { name = f:GetName() } end
  table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
  return list
end

local function isHidden(item)
  if not item.ldb then return db.hidden[item.name] end
  local b = ldbIcon():GetMinimapButton(item.name)
  return db.hidden[item.name] or (b and b.db and b.db.hide)
end

local function applyButtons()
  -- LibDBIcon buttons hidden in ShutUp are hidden again each login: some addons reset their own setting (Leatrix
  -- Plus sets hide = false on every LeaPlusCustomIcon_ button it builds)
  local lib = ldbIcon()
  if lib then
    for _, name in ipairs(lib:GetButtonList()) do
      local b = lib:GetMinimapButton(name)
      if db.hidden[name] and b and b.db and not b.db.hide then
        b.db.hide = true
        lib:Hide(name)
      end
    end
  end
  for _, f in ipairs(plainButtons()) do
    if db.hidden[f:GetName()] then
      if not ours[f] then
        ours[f] = true
        f:Hide()
        if not hooked[f] then
          hooked[f] = true
          hooksecurefunc(f, "Show", function(self)
            if ours[self] then self:Hide() end
          end)
        end
      end
    elseif ours[f] then
      ours[f] = nil
      f:Show()
    end
  end
end

local function setHidden(item, hide)
  if not item.ldb then
    db.hidden[item.name] = hide or nil
    applyButtons()
    return
  end
  db.hidden[item.name] = hide or nil
  local lib = ldbIcon()
  local b = lib:GetMinimapButton(item.name)
  if b and b.db then b.db.hide = hide end
  if hide then lib:Hide(item.name) else lib:Show(item.name) end
end

-- Style helpers (copied from TUF Core.lua) -----------------------------------------------------------
-- TUF's flat dark look only when TUF will load (installed and enabled); otherwise Blizzard's templates and borders.
-- ShutUp loads first, so this asks the addon list, not IsAddOnLoaded.

local tufFound, _, _, _, tufLoadable = pcall((C_AddOns or _G).GetAddOnInfo, "TUF")
local TUF = tufFound and tufLoadable and true or false

local BORDER, BORDER_HOVER = { 0.25, 0.25, 0.28, 1 }, { 0.6, 0.6, 0.65, 1 }
local DIALOG = { bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
  edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border", tile = true, tileSize = 32, edgeSize = 32,
  insets = { left = 11, right = 12, top = 12, bottom = 11 } }
local INSET = { bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 } }

-- Flat dark box with a 1 px border. Without TUF: a tooltip border on a dark background.
local function flat(f, r, g, b, a)
  if not TUF then
    f:SetBackdrop(INSET)
    f:SetBackdropColor(0, 0, 0, 0.6)
    f:SetBackdropBorderColor(0.6, 0.6, 0.6, 1)
    return
  end
  f:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
  f:SetBackdropColor(r or 0.04, g or 0.04, b or 0.05, a or 0.94)
  f:SetBackdropBorderColor(unpack(BORDER))
end

local function text(parent, template)
  return parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
end

-- Window background: flat with TUF, Blizzard's dialog border without it.
local function window(f)
  if TUF then return flat(f, 0.04, 0.04, 0.05, 0.97) end
  f:SetBackdrop(DIALOG)
end

-- Single-line text box: flat with TUF, Blizzard's input box without it.
local function editBox(parent)
  local e = CreateFrame("EditBox", nil, parent, TUF and "BackdropTemplate" or "InputBoxTemplate")
  if TUF then flat(e, 0.08, 0.08, 0.09, 1) end
  return e
end

-- Small flat button with a centered label (Blizzard's red button without TUF).
local function button(parent, label, w, h, onClick)
  if not TUF then
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, h or 20)
    b:SetNormalFontObject("GameFontNormalSmall")
    b:SetHighlightFontObject("GameFontHighlightSmall")
    b:SetText(label)
    b.text = b:GetFontString()
    b:SetScript("OnClick", onClick)
    return b
  end
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  flat(b, 0.08, 0.08, 0.09, 1)
  b:SetSize(w, h or 20)
  b.text = text(b, "GameFontNormalSmall")
  b.text:SetPoint("CENTER")
  b.text:SetText(label)
  b:SetScript("OnClick", onClick)
  b:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(unpack(BORDER_HOVER)) end)
  b:SetScript("OnLeave", function(self) self:SetBackdropBorderColor(unpack(BORDER)) end)
  return b
end

-- Flat close button for the top right corner.
local function closeButton(parent)
  if not TUF then
    local c = CreateFrame("Button", nil, parent, "UIPanelCloseButton")
    c:SetSize(24, 24)
    c:SetPoint("TOPRIGHT", -6, -6)
    return
  end
  local b = button(parent, "", 20, 20, function() parent:Hide() end)
  b:SetPoint("TOPRIGHT", -4, -4)
  for _, angle in ipairs({ 45, -45 }) do
    local line = b:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(0.85, 0.85, 0.85, 1)
    line:SetSize(12, 2)
    line:SetPoint("CENTER")
    line:SetRotation(math.rad(angle))
  end
end

-- Scrolling list: rows of rowH px filling the box; init(row) once per row, draw(row, item) per shown item.
-- box.set(items) shows a new list; the mouse wheel scrolls.
local function list(parent, rowH, init, draw)
  local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  flat(box, 0.06, 0.06, 0.07, 1)
  box.rows, box.items, box.offset = {}, {}, 0
  local thumb = box:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(0.5, 0.5, 0.55, 0.8)
  thumb:SetWidth(3)

  function box.redraw()
    local n = math.max(0, math.floor((box:GetHeight() - 4) / rowH))
    local maxOffset = math.max(0, #box.items - n)
    box.offset = math.max(0, math.min(box.offset, maxOffset))
    for i = 1, n do
      local row = box.rows[i]
      if not row then
        row = CreateFrame("Button", nil, box)
        row:SetHeight(rowH)
        row:SetPoint("TOPLEFT", 2, -2 - (i - 1) * rowH)
        row:SetPoint("TOPRIGHT", -8, -2 - (i - 1) * rowH)
        row:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
        row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.06)
        init(row)
        box.rows[i] = row
      end
      local item = box.items[i + box.offset]
      row.item = item
      row:SetShown(item ~= nil)
      if item then draw(row, item) end
    end
    for i = n + 1, #box.rows do box.rows[i]:Hide() end
    thumb:SetShown(maxOffset > 0)
    if maxOffset > 0 then
      local h = box:GetHeight() - 4
      local th = math.max(20, h * n / #box.items)
      thumb:SetHeight(th)
      thumb:ClearAllPoints()
      thumb:SetPoint("TOPRIGHT", -2, -2 - (h - th) * box.offset / maxOffset)
    end
  end

  function box.set(items)
    box.items = items
    box.redraw()
  end

  box:EnableMouseWheel(true)
  box:SetScript("OnMouseWheel", function(_, delta)
    box.offset = box.offset - delta * 3
    box.redraw()
  end)
  box:SetScript("OnSizeChanged", box.redraw)
  return box
end

-- Window --------------------------------------------------------------------------------------------------------

local WIDTH = 380
local f = CreateFrame("Frame", "ShutUpFrame", UIParent, "BackdropTemplate")
f:SetWidth(WIDTH)
f:SetPoint("CENTER")
f:SetFrameStrata("DIALOG")
f:SetToplevel(true)
f:SetMovable(true)
f:SetClampedToScreen(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
f:SetScript("OnDragStart", f.StartMoving)
f:SetScript("OnDragStop", function(self)
  self:StopMovingOrSizing()
  local point, _, _, x, y = self:GetPoint()
  db.pos = { point, x, y }
end)
f:Hide()
window(f)
tinsert(UISpecialFrames, "ShutUpFrame") -- Esc closes it

local title = text(f, "GameFontNormal")
title:SetPoint("TOP", 0, TUF and -8 or -14) -- below the dialog border
title:SetText("ShutUp")
title:SetTextColor(1, 1, 1)
closeButton(f)

local y = -34

local function heading(label)
  local h = text(f, "GameFontNormal")
  h:SetPoint("TOPLEFT", 14, y)
  h:SetText(label)
  y = y - 22
  return h
end

local function checkAt(parent, x, cy, label, onClick)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetPoint("TOPLEFT", x, cy + 4)
  cb.label = text(parent)
  cb.label:SetPoint("LEFT", cb, "RIGHT", 4, 0)
  cb.label:SetText(label)
  cb:SetScript("OnClick", onClick)
  return cb
end

-- checkbox on the main window's next line
local function check(x, label, onClick)
  local cb = checkAt(f, x, y, label, onClick)
  y = y - 26
  return cb
end

-- Side window next to the main one (the Edit buttons open these). Only one shows at a time.
local panels = {}
local function panel(name, title, w, h)
  local p = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
  p:SetSize(w, h)
  p:SetPoint("TOPLEFT", f, "TOPRIGHT", 6, 0)
  p:SetFrameStrata("DIALOG")
  p:SetToplevel(true)
  p:SetMovable(true)
  p:SetClampedToScreen(true)
  p:EnableMouse(true)
  p:RegisterForDrag("LeftButton")
  p:SetScript("OnDragStart", p.StartMoving)
  p:SetScript("OnDragStop", p.StopMovingOrSizing)
  p:Hide()
  window(p)
  tinsert(UISpecialFrames, name)
  local t = text(p, "GameFontNormal")
  t:SetPoint("TOP", 0, TUF and -8 or -14)
  t:SetText(title)
  t:SetTextColor(1, 1, 1)
  closeButton(p)
  f:HookScript("OnHide", function() p:Hide() end)
  panels[#panels + 1] = p
  return p
end
local function togglePanel(p)
  local show = not p:IsShown()
  for _, o in ipairs(panels) do o:Hide() end
  p:SetShown(show)
end

-- Multiline word list in a dark box: one word or phrase per line, lowercased. onChange(list) as it is typed.
-- The text scrolls with the mouse wheel and follows the cursor; a thin bar on the right shows where it is.
local function wordBox(parent, onChange)
  local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  flat(frame, 0.06, 0.06, 0.07, 1)
  local sf = CreateFrame("ScrollFrame", nil, frame)
  sf:SetPoint("TOPLEFT", 6, -6)
  sf:SetPoint("BOTTOMRIGHT", -10, 6)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetWidth(parent:GetWidth() - 46)
  eb:SetMultiLine(true)
  eb:SetAutoFocus(false)
  eb:SetFontObject("ChatFontNormal")
  eb:SetScript("OnEscapePressed", eb.ClearFocus)
  sf:SetScrollChild(eb)
  frame:SetScript("OnMouseDown", function() eb:SetFocus() end)

  local thumb = frame:CreateTexture(nil, "OVERLAY")
  thumb:SetColorTexture(0.5, 0.5, 0.55, 0.8)
  thumb:SetWidth(3)
  local function scrollTo(v)
    sf:SetVerticalScroll(math.max(0, math.min(v, sf:GetVerticalScrollRange())))
  end
  local function paint()
    local range, h = sf:GetVerticalScrollRange(), frame:GetHeight() - 4
    thumb:SetShown(range > 0)
    if range > 0 then
      local th = math.max(20, h * sf:GetHeight() / (sf:GetHeight() + range))
      thumb:SetHeight(th)
      thumb:ClearAllPoints()
      thumb:SetPoint("TOPRIGHT", -2, -2 - (h - th) * sf:GetVerticalScroll() / range)
    end
  end
  sf:SetScript("OnScrollRangeChanged", function() scrollTo(sf:GetVerticalScroll()); paint() end)
  sf:SetScript("OnVerticalScroll", paint)
  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", function(_, delta) scrollTo(sf:GetVerticalScroll() - delta * 28) end)
  eb:SetScript("OnCursorChanged", function(_, _, y, _, h)
    local top, cur, view = -y, sf:GetVerticalScroll(), sf:GetHeight()
    if top < cur then scrollTo(top) elseif top + h > cur + view then scrollTo(top + h - view) end
  end)
  eb:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    local list = {}
    for line in (self:GetText() .. "\n"):gmatch("(.-)\n") do
      local w = strtrim(line):lower()
      if w ~= "" then list[#list + 1] = w end
    end
    onChange(list)
  end)
  frame.edit = eb
  return frame
end

local function box(rowH, rows, init, draw)
  local b = list(f, rowH, init, draw)
  b:SetPoint("TOPLEFT", 14, y)
  b:SetPoint("TOPRIGHT", -14, y)
  b:SetHeight(rowH * rows + 4)
  y = y - rowH * rows - 16
  return b
end

-- one line of text per row; the full message shows in a tooltip.
-- Right-click lets that exact message through from now on (db.allowed) and prints it.
local NONE = { "|cff808080" .. L["None."] .. "|r" }

-- Confirmation dialog, copied from TUF ns.confirm (Core.lua): onAccept() runs on Accept or Enter,
-- Esc or Cancel closes it. One at a time: a new question replaces the old one.
local dlg = CreateFrame("Frame", "ShutUpDialog", UIParent, "BackdropTemplate")
window(dlg)
dlg:SetFrameStrata("FULLSCREEN_DIALOG")
dlg:SetToplevel(true)
dlg:SetWidth(360)
dlg:SetPoint("TOP", 0, -180)
dlg:EnableMouse(true)
dlg:Hide()
dlg.text = text(dlg, "GameFontHighlight")
dlg.text:SetPoint("TOP", 0, -20)
dlg.text:SetWidth(320)
function dlg.accept()
  local run = dlg.onAccept
  dlg:Hide()
  if run then run() end
end
dlg.yes = button(dlg, ACCEPT or "Accept", 120, 22, dlg.accept)
dlg.yes:SetPoint("BOTTOMRIGHT", dlg, "BOTTOM", -4, 14)
if TUF then
  dlg.yes:SetBackdropBorderColor(unpack(BORDER_HOVER)) -- the default button, as TUF marks it
  dlg.yes:SetScript("OnLeave", nil)
end
dlg.no = button(dlg, CANCEL or "Cancel", 120, 22, function() dlg:Hide() end)
dlg.no:SetPoint("BOTTOMLEFT", dlg, "BOTTOM", 4, 14)
-- Esc closes only this dialog, Enter accepts; in combat the key can't be kept from the game.
dlg:EnableKeyboard(true)
dlg:SetScript("OnShow", function(self)
  if not InCombatLockdown() then self:SetPropagateKeyboardInput(true) end
  PlaySound(SOUNDKIT.IG_MAINMENU_OPEN)
end)
dlg:SetScript("OnKeyDown", function(self, key)
  local mine = key == "ESCAPE" or key == "ENTER"
  if not InCombatLockdown() then self:SetPropagateKeyboardInput(not mine) end
  if key == "ESCAPE" then self:Hide() elseif mine then self.accept() end
end)
local function confirm(question, onAccept)
  dlg.onAccept = onAccept
  dlg.text:SetText(question)
  dlg:SetHeight(20 + dlg.text:GetStringHeight() + 18 + 22 + 14)
  dlg:Hide()
  dlg:Show()
end

local function allow(msg)
  db.allowed[msg] = true
  for i = #silencedList, 1, -1 do
    if silencedList[i] == msg then table.remove(silencedList, i) end
  end
  DEFAULT_CHAT_FRAME:AddMessage(msg)
  refresh()
end
local function silenceAgain(msg)
  db.allowed[msg] = nil
  refresh()
end
local function initText(row)
  row.text = text(row)
  row.text:SetPoint("LEFT", 4, 0)
  row.text:SetPoint("RIGHT", -2, 0)
  row.text:SetJustifyH("LEFT")
  row.text:SetWordWrap(false)
  row:RegisterForClicks("RightButtonUp")
  row:SetScript("OnClick", function(self)
    if self.item == NONE[1] then return end
    GameTooltip:Hide()
    local msg = self.item
    if db.allowed[msg] then
      confirm(L["Silence this message again?"] .. "\n\n" .. msg, function() silenceAgain(msg) end)
    else
      confirm(L["Always let this message through?"] .. "\n\n" .. msg, function() allow(msg) end)
    end
  end)
  row:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(self.item, 1, 1, 1, 1, true)
    if db.allowed[self.item] then
      GameTooltip:AddLine(L["Allowed. Right-click: silence it again"], 0.6, 0.6, 0.6)
    elseif self.item ~= NONE[1] then
      GameTooltip:AddLine(L["Right-click: always let this message through"], 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", GameTooltip_Hide)
end
local function drawText(row, item) row.text:SetText(item) end

-- Sub-option checkbox: greyed out while its main option is off.
local function setEnabled(cb, on)
  cb:SetEnabled(on)
  local c = on and 1 or 0.5
  cb.label:SetTextColor(c, c, c)
end

-- Startup messages settings (Edit button): the switches, the silencing window, the update words and the
-- allowed messages.
local sp = panel("ShutUpStartupFrame", L["Startup messages"], 360, 420)
local silenceCheck, subCheck
silenceCheck = checkAt(sp, 14, -34, L["Silence addon startup messages"], function(self)
  db.silence = self:GetChecked() and true or false
  setEnabled(subCheck, db.silence)
end)
subCheck = checkAt(sp, 34, -60, L["Also show update messages in chat"], function(self)
  db.updatesInChat = self:GetChecked() and true or false
end)

local secLabel = text(sp)
secLabel:SetPoint("TOPLEFT", 18, -92)
secLabel:SetText(L["Silence for"])
local secBox = editBox(sp)
secBox:SetSize(44, 20)
secBox:SetPoint("LEFT", secLabel, "RIGHT", 6, 0)
local secLabel2 = text(sp)
secLabel2:SetPoint("LEFT", secBox, "RIGHT", 6, 0)
secLabel2:SetText(L["seconds after login (next /reload)"])
secBox:SetAutoFocus(false)
secBox:SetNumeric(true)
secBox:SetMaxLetters(3)
secBox:SetFontObject("ChatFontNormal")
secBox:SetTextInsets(6, 6, 0, 0)
secBox:SetScript("OnEscapePressed", secBox.ClearFocus)
secBox:SetScript("OnEnterPressed", secBox.ClearFocus)
secBox:SetScript("OnTextChanged", function(self, userInput)
  local n = tonumber(self:GetText())
  if userInput and n then db.startupSeconds = n end
end)
secBox:SetScript("OnEditFocusLost", function(self) self:SetText(db.startupSeconds) end)

local wordsHead = text(sp, "GameFontNormal")
wordsHead:SetPoint("TOPLEFT", 14, -124)
wordsHead:SetText(L["Update words"])
local wordsHint = text(sp, "GameFontDisableSmall")
wordsHint:SetPoint("TOPLEFT", 14, -142)
wordsHint:SetPoint("RIGHT", -14, 0)
wordsHint:SetJustifyH("LEFT")
wordsHint:SetText(L["One per line, any case. Addon lines with one of them count as update notices, silenced at any time, not only at startup."])
local words = wordBox(sp, function(list) db.updateWords = list end)
words:SetPoint("TOPLEFT", 14, -170)
words:SetPoint("TOPRIGHT", -14, -170)
words:SetHeight(96)
local wordsReset = button(sp, L["Reset to defaults"], 120, 20, function()
  db.updateWords = nil
  words.edit:ClearFocus()
  words.edit:SetText(table.concat(ns.UPDATE_WORDS, "\n"))
end)
wordsReset:SetPoint("TOPRIGHT", -14, -120)

local allowedHead = text(sp, "GameFontNormal")
allowedHead:SetPoint("TOPLEFT", 14, -280)
local allowedBox = list(sp, 16, initText, drawText)
allowedBox:SetPoint("TOPLEFT", 14, -298)
allowedBox:SetPoint("TOPRIGHT", -14, -298)
allowedBox:SetHeight(16 * 6 + 4)
sp:SetScript("OnShow", function()
  secBox:SetText(db.startupSeconds)
  words.edit:SetText(table.concat(db.updateWords or ns.UPDATE_WORDS, "\n"))
  refresh()
end)

-- messages silenced this session; right-click one to allow it
heading(L["Startup messages"])
local startupEdit = button(f, L["Edit"], 50, 20, function() togglePanel(sp) end)
startupEdit:SetPoint("TOPRIGHT", -38, y + 25) -- same column as the Chat Edit button (left of its +/- toggle)
local silencedHead = heading("")
local silencedBox = box(16, 8, initText, drawText)

-- minimap buttons: one checkbox each
local buttonsHead = heading(L["Minimap buttons"])
-- search box on the heading's line (same look as the TUF trainer search)
local query = ""
local buttonsBox -- set below; the search box scrolls it back to the top
local search = editBox(f)
search:SetSize(150, 20)
search:SetPoint("TOPRIGHT", -14, y + 25)
search:SetAutoFocus(false)
search:SetFontObject("ChatFontNormal")
search:SetTextInsets(6, 6, 0, 0)
search:SetScript("OnEscapePressed", search.ClearFocus)
search:SetScript("OnEnterPressed", search.ClearFocus)
local hint = text(search, "GameFontDisableSmall")
hint:SetPoint("LEFT", 6, 0)
hint:SetText(L["Search"])
search:SetScript("OnTextChanged", function(self)
  query = strtrim(self:GetText()):lower()
  hint:SetShown(self:GetText() == "")
  buttonsBox.offset = 0
  refresh()
end)
buttonsBox = box(22, 7, function(row)
  row.cb = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
  row.cb:SetSize(22, 22)
  row.cb:SetPoint("LEFT")
  row.cb:SetScript("OnClick", function(self)
    setHidden(row.item, not self:GetChecked())
  end)
  row:SetScript("OnClick", function(self) self.cb:Click() end)
  row.text = text(row)
  row.text:SetPoint("LEFT", row.cb, "RIGHT", 4, 0)
end, function(row, item)
  row.cb:SetChecked(not isHidden(item))
  row.text:SetText(item.name)
end)

-- Word editor for the ad filter (Edit button): one list per ad type, saved in db.adWords[type] as it is typed.
-- A type with no saved list uses its defaults (Filter.lua).

local ed = panel("ShutUpWordsFrame", L["Ad filter words"], 360, 340)

local edType = ns.AD_TYPES[1]
local typeButtons = {}
local edWords, edRefresh

for i, t in ipairs(ns.AD_TYPES) do
  local b = button(ed, L[t.label], 64, 20, function()
    edType = t
    edWords.edit:ClearFocus()
    edRefresh()
  end)
  b:SetPoint("TOPLEFT", 14 + (i - 1) * 67, -34)
  if TUF then
    b:SetScript("OnLeave", function(self)
      if edType ~= t then self:SetBackdropBorderColor(unpack(BORDER)) end
    end)
  end
  b.type = t
  typeButtons[i] = b
end

local edHint = text(ed, "GameFontDisableSmall")
edHint:SetPoint("TOPLEFT", 14, -64)
edHint:SetPoint("RIGHT", -14, 0)
edHint:SetJustifyH("LEFT")
edHint:SetText(L["One word or phrase per line. Each one matches the start of a word, in any case: \"port\" catches ports and portales, not report. Changes apply at once."])

edWords = wordBox(ed, function(list) db.adWords[edType.key] = list end)
edWords:SetPoint("TOPLEFT", 14, -94)
edWords:SetPoint("BOTTOMRIGHT", -14, 44)

edRefresh = function()
  for _, b in ipairs(typeButtons) do
    local on = b.type == edType
    b.text:SetTextColor(1, on and 1 or 0.82, on and 1 or 0)
    if TUF then b:SetBackdropBorderColor(unpack(on and BORDER_HOVER or BORDER))
    elseif on then b:LockHighlight() else b:UnlockHighlight() end
  end
  edWords.edit:SetText(table.concat(db.adWords[edType.key] or edType.words, "\n"))
end

local edReset = button(ed, L["Reset to defaults"], 120, 22, function()
  db.adWords[edType.key] = nil
  edWords.edit:ClearFocus()
  edRefresh()
end)
edReset:SetPoint("BOTTOMLEFT", 14, 14)
ed:SetScript("OnShow", edRefresh)

-- service ads, last so opening its list only makes the window taller
heading(L["Chat"])
local adsCheck, adsToggle, adsBaseH, note
local adChecks = {}
local function refreshAds()
  for _, cb in ipairs(adChecks) do
    cb:SetChecked(db.ads[cb.key])
    setEnabled(cb, db.muteAds)
    cb:SetShown(db.adsOpen)
    cb.label:SetShown(db.adsOpen)
  end
  adsToggle.text:SetText(db.adsOpen and "-" or "+")
  f:SetHeight(adsBaseH + note:GetStringHeight() + (db.adsOpen and #adChecks * 26 or 0))
end
adsCheck = check(14, L["Mute service ads (say, yell, channels)"], function(self)
  db.muteAds = self:GetChecked() and true or false
  refreshAds()
end)
adsToggle = button(f, "+", 20, 20, function()
  db.adsOpen = not db.adsOpen
  refreshAds()
end)
adsToggle:SetPoint("TOPRIGHT", -14, y + 28)
local adsEdit = button(f, L["Edit"], 50, 20, function() togglePanel(ed) end)
adsEdit:SetPoint("RIGHT", adsToggle, "LEFT", -4, 0)
adsBaseH = -y + 18 -- plus the note's height (one or two lines)
for _, t in ipairs(ns.AD_TYPES) do
  local cb = check(34, L[t.label], function(self) db.ads[t.key] = self:GetChecked() and true or false end)
  cb.key = t.key
  adChecks[#adChecks + 1] = cb
end

note = text(f, "GameFontDisableSmall")
note:SetPoint("BOTTOMLEFT", 14, 12)
note:SetPoint("BOTTOMRIGHT", -14, 12) -- same side margins as the rest; long text wraps
note:SetJustifyH("LEFT")
note:SetText(L["Unchecked buttons stay hidden. Silence changes apply on next /reload."])

refresh = function()
  if not f:IsShown() then return end
  silenceCheck:SetChecked(db.silence)
  subCheck:SetChecked(db.updatesInChat)
  setEnabled(subCheck, db.silence)
  adsCheck:SetChecked(db.muteAds)
  refreshAds()
  silencedHead:SetText(L["Silenced this session (%d)"]:format(#silencedList))
  silencedBox.set(#silencedList > 0 and silencedList or NONE)
  local allowed = {}
  for msg in pairs(db.allowed) do allowed[#allowed + 1] = msg end
  table.sort(allowed)
  allowedHead:SetText(L["Allowed messages (%d)"]:format(#allowed))
  allowedBox.set(#allowed > 0 and allowed or NONE)
  local all, list = buttons(), {}
  for _, item in ipairs(all) do
    if item.name:lower():find(query, 1, true) then list[#list + 1] = item end
  end
  buttonsHead:SetText(query == "" and L["Minimap buttons (%d)"]:format(#all)
    or L["Minimap buttons (%d of %d)"]:format(#list, #all))
  buttonsBox.set(list)
end
f:SetScript("OnShow", refresh)

local function toggle() f:SetShown(not f:IsShown()) end

-- Minimap button ------------------------------------------------------------------------------------------------

mini = CreateFrame("Button", "ShutUpMinimapButton", Minimap)
mini:SetSize(32, 32)
mini:SetFrameStrata("MEDIUM")
mini:SetFrameLevel(8)
local miniIcon = mini:CreateTexture(nil, "BACKGROUND")
miniIcon:SetTexture(ICON)
miniIcon:SetSize(20, 20)
miniIcon:SetPoint("CENTER")
local miniBorder = mini:CreateTexture(nil, "OVERLAY")
miniBorder:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
miniBorder:SetSize(54, 54)
miniBorder:SetPoint("TOPLEFT")
mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

local function placeMini()
  local a = math.rad(db.minimap)
  mini:ClearAllPoints()
  local r = Minimap:GetWidth() / 2 + 5 -- follows the minimap's size (scaled or square minimaps)
  mini:SetPoint("CENTER", Minimap, "CENTER", r * math.cos(a), r * math.sin(a))
end
mini:RegisterForDrag("LeftButton")
mini:SetScript("OnDragStart", function(self)
  self:SetScript("OnUpdate", function()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local s = Minimap:GetEffectiveScale()
    db.minimap = math.deg(math.atan2(cy / s - my, cx / s - mx))
    placeMini()
  end)
end)
mini:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
mini:SetScript("OnClick", toggle)
mini:SetScript("OnEnter", function(self)
  GameTooltip:SetOwner(self, "ANCHOR_LEFT")
  GameTooltip:AddLine("ShutUp", 1, 1, 1)
  GameTooltip:AddLine(L["Click: options. Drag: move."])
  GameTooltip:Show()
end)
mini:SetScript("OnLeave", GameTooltip_Hide)

SLASH_SHUTUP1 = "/shutup"
SlashCmdList.SHUTUP = toggle

-- Events --------------------------------------------------------------------------------------------------------

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(self, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= addonName then return end
    ShutUpDB = ShutUpDB or {}
    for k, v in pairs(DEFAULTS) do
      if ShutUpDB[k] == nil then ShutUpDB[k] = v end
    end
    for _, t in ipairs(ns.AD_TYPES) do
      if ShutUpDB.ads[t.key] == nil then ShutUpDB.ads[t.key] = true end
    end
    ShutUpDB.hideButtons, ShutUpDB.showUpdates, ShutUpDB.updates = nil, nil, nil -- old options (0.1 to 0.5)
    ShutUpDB.muteLogins, ShutUpDB.muteFriendLogins = nil, nil -- removed in 0.9.5: the game mutes these itself
    db = ShutUpDB
    if db.pos then
      f:ClearAllPoints()
      f:SetPoint(db.pos[1], UIParent, db.pos[1], db.pos[2], db.pos[3])
    end
    placeMini()
  else -- PLAYER_ENTERING_WORLD: every login, reload and zone change
    local inInstance = IsInInstance()
    setFilters(not inInstance)
    if inInstance then startup = false end
    if self.seen then return end
    self.seen = true
    C_Timer.After(db.startupSeconds, function() startup = false end) -- OpenMap prints its notice 6 s after its own setup
    C_Timer.After(3, applyButtons) -- late buttons (LibDBIcon, load-on-demand addons) appear after login
    local lib = ldbIcon()
    if lib and lib.RegisterCallback then -- and buttons made later still (Leatrix Plus builds its own)
      lib.RegisterCallback(ns, "LibDBIcon_IconCreated", function() C_Timer.After(0, applyButtons) end)
    end
  end
end)
