-- Translations. L[english] is the text in the client's language: Spanish on esES and esMX clients, else the
-- English key itself. Format strings are keys too: L["Allowed messages (%d)"]:format(n). Same pattern as
-- TUF Locale.lua.
local _, ns = ...

ns.L = setmetatable({}, { __index = function(_, k) return k end })

local ES = {
  ["Silence this message again?"] = "¿Volver a silenciar este mensaje?",
  ["Always let this message through?"] = "¿Dejar pasar siempre este mensaje?",
  ["Allowed. Right-click: silence it again"] = "Permitido. Clic derecho: volver a silenciarlo",
  ["Right-click: always let this message through"] = "Clic derecho: dejar pasar siempre este mensaje",
  ["Silence addon startup messages"] = "Silenciar los mensajes de inicio de addons",
  ["Also show update messages in chat"] = "Mostrar igual los avisos de actualización",
  ["Silence for"] = "Silenciar durante",
  ["seconds after login (next /reload)"] = "segundos tras entrar (próximo /reload)",
  ["Update words"] = "Palabras de actualización",
  ["One per line, any case. Addon lines with one of them count as update notices, silenced at any time, not only at startup."] =
    "Una por línea, en mayúsculas o minúsculas. Las líneas de addons que tengan una cuentan como avisos de actualización y se silencian siempre, no solo al inicio.",
  ["Reset to defaults"] = "Restaurar",
  ["Startup messages"] = "Mensajes de inicio",
  ["Edit"] = "Editar",
  ["Minimap buttons"] = "Botones del minimapa",
  ["Search"] = "Buscar",
  ["Ad filter words"] = "Palabras del filtro de anuncios",
  ["One word or phrase per line. Each one matches the start of a word, in any case: \"port\" catches ports and portales, not report. Changes apply at once."] =
    "Una palabra o frase por línea. Cada una coincide con el inicio de una palabra, en mayúsculas o minúsculas: \"port\" atrapa ports y portales, no report. Los cambios se aplican al instante.",
  ["Chat"] = "Chat",
  ["Mute service ads (say, yell, channels)"] = "Silenciar anuncios (decir, gritar, canales)",
  ["Unchecked buttons stay hidden. Silence changes apply on next /reload."] =
    "Botones sin marcar: ocultos. El silencio cambia tras /reload.",
  ["Silenced this session (%d)"] = "Silenciados en esta sesión (%d)",
  ["Allowed messages (%d)"] = "Mensajes permitidos (%d)",
  ["Minimap buttons (%d)"] = "Botones del minimapa (%d)",
  ["Minimap buttons (%d of %d)"] = "Botones del minimapa (%d de %d)",
  ["Click: options. Drag: move."] = "Clic: opciones. Arrastrar: mover.",
  ["None."] = "Ninguno.",
  ["Portals"] = "Portales",
  ["Water"] = "Agua",
  ["Lockpicking"] = "Ganzúas",
  ["Enchanting"] = "Encantar",
  ["Custom"] = "Propias",
}

local locale = GetLocale and GetLocale() or "enUS"
if locale == "esES" or locale == "esMX" then
  for k, v in pairs(ES) do rawset(ns.L, k, v) end
end
