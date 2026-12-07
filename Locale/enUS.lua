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
L.SCENE_NAME_RESERVED = "That name is used by a command. Choose another."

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

-- Activity log sentences. Arguments: scene name, line text, roll, chance, seconds left.
L.LOG_SAID = "Said a line from %s: %s"
L.LOG_PRIMED = "A line from %s is ready; press a key or click to say it."
L.LOG_EXPIRED = "A line from %s was not said in time."
L.LOG_CHANCE = "%s did not fire (rolled %d, needed %d or less)."
L.LOG_COOLDOWN = "%s is cooling down (%d s left)."
L.LOG_GLOBAL = "Held back to avoid chatter (%d s left)."
L.LOG_MUTED = "Muted, so nothing was said."
L.LOG_OOC = "Out of character, so nothing was said."
L.LOG_PAUSED = "Paused, so nothing was said."
L.LOG_DISABLED = "%s is switched off."
L.LOG_NOLINES = "%s has no line that can be said right now."
L.LOG_NOSCENE = "The moment has no scene to play."
L.LOG_SETTLING = "Just logged in, so nothing was said yet."
L.LOG_UNKNOWN = "Something happened that this version cannot describe (%s)."
L.LOG_SCENE_UNKNOWN = "a scene"

-- Moment types and their filters, written from the player's side.
L["MOMENT_GROUP_combat"] = "Combat"
L["MOMENT_GROUP_spell"] = "Spells"
L["MOMENT_GROUP_gather"] = "Gathering"
L["MOMENT_combat.enter"] = "I enter combat"
L["MOMENT_combat.leave"] = "I leave combat"
L["MOMENT_combat.lowHealth"] = "My health runs low"
L["MOMENT_combat.death"] = "I die"
L["MOMENT_combat.kill"] = "I kill an enemy"
L["MOMENT_spell.cast"] = "I cast a spell"
L["MOMENT_gather"] = "I gather something"
L["FILTER_threshold"] = "Health below (%)"
L["FILTER_name"] = "Name contains"
L["FILTER_rareOnly"] = "Rare enemies only"
L["FILTER_spell"] = "Spell name"
L["FILTER_on"] = "Cast on"
L["FILTER_kind"] = "Kind of spell"
L["FILTER_skill"] = "Skill"
L["CHOICE_any"] = "Any"
L["CHOICE_self"] = "Myself"
L["CHOICE_friend"] = "A friend"
L["CHOICE_enemy"] = "An enemy"
L["CHOICE_helpful"] = "Helpful"
L["CHOICE_harmful"] = "Harmful"
L["CHOICE_herbalism"] = "Herbalism"
L["CHOICE_mining"] = "Mining"
L["CHOICE_skinning"] = "Skinning"
L["CHOICE_fishing"] = "Fishing"

-- Slash commands.
L.NO_WINDOW_YET = "The In Character window is not available yet. Type /inchar and a scene name to say a line."
L.NO_SCENE = "No scene called \"%s\" in this voice."
L.SLASH_NOT_YET = "That command is not available yet."
L.SLASH_MUTED = "Muted. Nothing will be said until you unmute."
L.SLASH_UNMUTED = "Unmuted."
L.SLASH_NOW_OOC = "Out of character. Nothing will be said."
L.SLASH_NOW_IC = "In character."
L.SLASH_VOICE_USAGE = "Usage: /inchar voice <name>. Voices: %s"
L.SLASH_VOICE_NOW = "Now speaking as %s."
L.SLASH_VOICE_UNKNOWN = "No voice called \"%s\"."
L.SLASH_PACE_NOW = "Pacing is now %s."
L.SLASH_PACE_CURRENT = "Pacing is %s. Choices: %s."
L.SLASH_LOG_EMPTY = "Nothing in the activity log yet."
L.SLASH_TEST_USAGE = "Usage: /inchar test <scene>"
L.SLASH_TEST_LINE = "Test of %s (%s): %s"
L.SLASH_TEST_EMOTE = " [/%s]"
L.SLASH_TEST_NOLINES = "%s has no line to preview."

-- Key bindings.
L.BINDING_HEADER = "In Character"
L.BINDING_SPEAK = "Say the waiting line"

BINDING_HEADER_INCHARACTER = L.BINDING_HEADER
BINDING_NAME_INCHARACTER_SPEAK = L.BINDING_SPEAK

ns.L = L
