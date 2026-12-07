local _, ns = ...

-- Missing keys return the key itself; calling L("KEY", ...) formats it.
local L = setmetatable({}, {
  __index = function(_, key) return key end,
  __call = function(t, key, ...)
    local text = rawget(t, key) or key
    if select("#", ...) > 0 then return string.format(text, ...) end
    return text
  end,
})

L.ERROR = "In Character: error in %s: %s"

-- Saved-data repair notes; each takes a count.
L.SCHEMA_RESET = "Saved data was unreadable and was reset (%d)."
L.SCHEMA_TYPE = "Saved data: %d field(s) of the wrong type were reset to their defaults."
L.SCHEMA_CHANNEL = "Saved data: %d unknown channel(s) were changed to Say."
L.SCHEMA_RANGE = "Saved data: %d value(s) outside their allowed range were adjusted."
L.SCHEMA_CUT = "Saved data: %d line(s) over 255 bytes were shortened."
L.SCHEMA_IDS = "Saved data: %d duplicate or invalid id(s) were re-issued."
L.SCHEMA_NAMES = "Saved data: %d duplicate scene name(s) were renamed."
L.SCHEMA_WHEEL = "Saved data: %d wheel slot(s) or page(s) were repaired."
L.SCHEMA_CHARS = "Saved data: %d character(s) pointing at a missing voice were unmapped."
L.SCHEMA_DROPPED = "Saved data: %d unusable entr(ies) were removed."

-- Store errors.
L.VOICE_IN_USE = "That voice is in use by this character. Switch to another voice first."
L.VOICE_NEW_NAME = "New voice"
L.VOICE_MISSING = "That voice does not exist."
L.VOICE_NAME_EMPTY = "A voice needs a name."
L.VOICE_NAME_TAKEN = "Another voice already has that name."
L.SCENE_MISSING = "That scene does not exist."
L.SCENE_NAME_EMPTY = "A scene needs a name."
L.SCENE_NAME_TAKEN = "A scene with that name already exists."

-- Persona and variables.
L.HONORIFIC_F = "madam"
L.HONORIFIC_M = "sir"
L.TIME_MORNING = "morning"
L.TIME_AFTERNOON = "afternoon"
L.TIME_EVENING = "evening"
L.TIME_NIGHT = "night"
L.VARGROUP_PLAYER = "You"
L.VARGROUP_TARGET = "Target"
L.VARGROUP_PLACE = "Place"
L.VARGROUP_WORLD = "World"
L["VAR_player.name"] = "Your character's name"
L["VAR_player.title"] = "Your title"
L["VAR_player.gameName"] = "Your game name"
L["VAR_player.class"] = "Your class"
L["VAR_player.race"] = "Your race"
L["VAR_player.level"] = "Your level"
L["VAR_player.guild"] = "Your guild"
L["VAR_player.health"] = "Your health"
L["VAR_target.name"] = "Target's name"
L["VAR_target.gameName"] = "Target's game name"
L["VAR_target.class"] = "Target's class"
L["VAR_target.race"] = "Target's race"
L["VAR_target.they"] = "Target: they / she / he"
L["VAR_target.them"] = "Target: them / her / him"
L["VAR_target.their"] = "Target: their / her / his"
L["VAR_target.honorific"] = "Target's honorific"
L["VAR_mouseover.name"] = "Mouseover's name"
L["VAR_zone"] = "Zone"
L["VAR_subzone"] = "Subzone"
L["VAR_time"] = "Time of day"
L["VAR_spell"] = "Spell name"
L["VAR_steps"] = "Steps taken"

ns.L = L
