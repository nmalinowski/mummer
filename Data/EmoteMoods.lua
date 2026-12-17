local _, ns = ...

-- The mood of each well-known emote, by the token DoEmote takes, for the emote browser's moods and
-- the random emote key. Tokens a client lacks are simply never shown. Lua 5.1 only.
ns.Data = ns.Data or {}

ns.Data.EmoteMoods = {
  order = { "friendly", "happy", "silly", "romantic", "sad", "angry", "rude", "combat" },
  -- The moods the random emote key draws from when there are no favourites.
  playful = { friendly = true, happy = true, silly = true },
  tokens = {
    WAVE = "friendly", BOW = "friendly", HELLO = "friendly", GREET = "friendly", WELCOME = "friendly",
    HUG = "friendly", THANK = "friendly", SALUTE = "friendly", NOD = "friendly", CURTSEY = "friendly",
    BYE = "friendly", BECKON = "friendly", AGREE = "friendly", HIGHFIVE = "friendly",
    CHEER = "happy", LAUGH = "happy", CLAP = "happy", APPLAUD = "happy", SMILE = "happy", GRIN = "happy",
    GIGGLE = "happy", CHUCKLE = "happy", DANCE = "happy", HAPPY = "happy", GLAD = "happy", ROFL = "happy",
    CHICKEN = "silly", FLEX = "silly", SILLY = "silly", TRAIN = "silly", FART = "silly", BURP = "silly",
    MOO = "silly", BONK = "silly", POKE = "silly", TICKLE = "silly", GOLFCLAP = "silly", SHIMMY = "silly",
    FIDGET = "silly", WHISTLE = "silly", BOGGLE = "silly", MEOW = "silly", OOM = "combat",
    KISS = "romantic", FLIRT = "romantic", LOVE = "romantic", BLUSH = "romantic", WINK = "romantic",
    SEXY = "romantic", CUDDLE = "romantic",
    CRY = "sad", SIGH = "sad", MOURN = "sad", SAD = "sad", SULK = "sad", FROWN = "sad", GROAN = "sad",
    PITY = "sad", APOLOGIZE = "sad", SHY = "sad",
    ANGRY = "angry", GLARE = "angry", GROWL = "angry", THREATEN = "angry", SNARL = "angry", FUME = "angry",
    RUDE = "rude", SPIT = "rude", MOCK = "rude", TAUNT = "rude", BORED = "rude", SNUB = "rude",
    RASP = "rude", INSULT = "rude", CHARGE = "combat", ROAR = "combat", ATTACKMYTARGET = "combat",
    HEALME = "combat", HELPME = "combat", FLEE = "combat", OPENFIRE = "combat", INCOMING = "combat",
    FOLLOW = "combat", WAIT = "combat",
  },
}
