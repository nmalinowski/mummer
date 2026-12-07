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
  },
}
