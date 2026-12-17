local _, ns = ...

-- The starter scenes every new voice begins with. Original text, keyed by locale so a later locale
-- file can replace ns.Data.Starter[locale]; the installer falls back to enUS. Lua 5.1 only.
ns.Data = ns.Data or {}

ns.Data.Starter = {
  enUS = {
    {
      name = "Greeting", channel = "SAY", tags = { "friendlyTarget" },
      lines = {
        "Well met, {target.name}.",
        "A good {time} to you, {target.name}.",
        "Hello there, {target.name}. Fair weather for travelling.",
        "Greetings, {target.name}. May the road treat you kindly.",
        "Ah, {target.name}. A friendly face is welcome in {zone}.",
        "Peace to you, {target.name}.",
      },
    },
    {
      name = "Farewell", channel = "SAY", tags = {  },
      lines = {
        "Safe travels, {target.name}.",
        "Until we meet again, {target.name}.",
        "I must be on my way. Take care.",
        "Farewell. May your road be short and your pack be light.",
        "The road calls me onward. Be well.",
        "Go gently, {target.name}.",
      },
    },
    {
      name = "Combat", channel = "YELL", tags = { "combat" },
      lines = {
        "Stand and fight!",
        "You picked the wrong traveller!",
        "Steel yourself!",
        "Come on, then!",
        "Let this end quickly!",
        "I will not yield!",
      },
    },
    {
      name = "Tavern", channel = "SAY", tags = { "rest" },
      lines = {
        "A warm hearth after a long road. Bliss.",
        "Something hot and a seat by the fire, please.",
        "Nothing beats a quiet corner in {zone}.",
        "Rest at last. My feet thank me.",
        "Long roads make for good stories. Shall I tell you one?",
        "Pull up a chair and share a cup.",
      },
    },
    {
      -- {lore} is empty in a zone with no tales, and an empty line is never sent.
      name = "Local lore", channel = "SAY", tags = { "rest" },
      lines = { "{lore}" },
    },
    {
      -- Played by the quirk key (Core/Keys.lua), by name; no moment of its own.
      name = "Quirks", channel = "EMOTE", tags = {  },
      lines = {
        "absently twists a loose thread round one finger.",
        "hums three notes of a tune and then forgets the rest.",
        "checks their pack for the third time, just to be sure.",
        "taps one foot, as if keeping time with a song nobody else hears.",
        "squints up at the sky and mutters something about the weather.",
        "rolls their shoulders and cracks their knuckles one by one.",
        "pats down their pockets, finds nothing missing, and looks faintly surprised.",
        "glances back over their shoulder for no reason at all.",
      },
    },
    {
      name = "Critter", channel = "EMOTE", tags = {  },
      moment = { type = "target.npc", filters = { kind = "critter" } },
      lines = {
        "crouches down and offers {target.name} a crumb from their pack.",
        "watches {target.name} scurry about, smiling despite themselves.",
        "pauses to let {target.name} cross the path first.",
        "whispers a quiet hello to {target.name}.",
        "tries very hard not to step on {target.name}.",
        "wonders aloud what {target.name} makes of all this adventuring.",
      },
    },
    {
      name = "Corpse", channel = "EMOTE", tags = {  },
      moment = { type = "target.npc", filters = { kind = "dead" } },
      lines = {
        "looks down at the fallen {target.name} for a long moment.",
        "nudges {target.name} with a boot, just to be sure.",
        "bows their head briefly over {target.name}.",
        "checks the pockets of {target.name}, out of habit more than hope.",
        "steps over {target.name} and wipes their hands clean.",
        "mutters a few words for {target.name}. Even foes deserve that much.",
      },
    },
  },
}
