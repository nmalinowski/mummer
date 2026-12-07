local _, ns = ...

-- Class scenes, per class token and locale. Each scene is tied to one signature spell id: the
-- installer asks the client for the spell's own name and drops the scene when it has none. A later
-- locale file replaces ns.Data.Classes[locale]; the installer falls back to enUS. Original text.
-- Spell ids (intended names) are listed in docs/in-game-checklist.md. Lua 5.1 only.
ns.Data = ns.Data or {}

ns.Data.Classes = {
  enUS = {
    WARRIOR = {
      {
        name = "Into the Fray", spell = 100,
        lines = {
          "Into the fray!",
          "No more waiting. Charge!",
          "Hold nothing back!",
          "Straight at them, shoulders squared.",
          "Make way, I am coming through.",
        },
      },
      {
        name = "Rally Cry", spell = 6673,
        lines = {
          "Stand with me!",
          "Raise your heads and your blades!",
          "Courage, all of you. We are not done.",
          "Let them hear us coming.",
          "Hearts up! Steel ready!",
        },
      },
      {
        name = "Thunder Underfoot", spell = 6343,
        lines = {
          "Feel the ground shake!",
          "Thunder rolls where I walk.",
          "That should get their attention.",
          "Make some room, will you?",
          "Let the earth answer.",
        },
      },
    },
    PALADIN = {
      {
        name = "A Hand Raised", spell = 633,
        lines = {
          "Hold on. You are not done yet.",
          "Steady now. I have you.",
          "Take my strength, friend.",
          "Not today. Not on my watch.",
          "Rise, and stand again.",
        },
      },
      {
        name = "Unbroken Light", spell = 642,
        lines = {
          "Nothing gets through this.",
          "I will not be moved.",
          "Let the light be my shield.",
          "Faith holds, even now.",
          "Try again. I will wait.",
        },
      },
      {
        name = "Justice Falls", spell = 853,
        lines = {
          "Enough of this!",
          "Be still and be heard.",
          "Justice has weight. Feel it.",
          "Stand down, {target.name}.",
          "That is the end of that.",
        },
      },
    },
    HUNTER = {
      {
        name = "Marked Quarry", spell = 1130,
        lines = {
          "I have my eye on you.",
          "Nowhere to run now.",
          "Mark them well, friend.",
          "The hunt begins.",
          "Patience, and then the shot.",
        },
      },
      {
        name = "Playing Dead", spell = 5384,
        lines = {
          "Nothing to see here.",
          "Quiet now. Let them pass.",
          "Dead as a stone, me.",
          "Hold your breath and wait.",
          "They always lose interest eventually.",
        },
      },
      {
        name = "Faithful Companion", spell = 136,
        lines = {
          "Easy, partner. I have you.",
          "Good one. You are doing fine.",
          "We look after our own.",
          "Hold still. Almost mended.",
          "Never leave a friend behind.",
        },
      },
    },
    ROGUE = {
      {
        name = "Into the Shade", spell = 1784,
        lines = {
          "Not a sound.",
          "The dark is a fine cloak.",
          "Now you see me. Now you do not.",
          "Soft steps, sharp eyes.",
          "Shh. Nobody is here.",
        },
      },
      {
        name = "Quick Feet", spell = 2983,
        lines = {
          "Run, run, run!",
          "Faster than they can follow!",
          "Dust and heels!",
          "Catch me if you can.",
          "Do not look back!",
        },
      },
      {
        name = "Light Fingers", spell = 921,
        lines = {
          "Hands are quicker than eyes.",
          "Such a heavy purse. Pity.",
          "I am only admiring the stitching.",
          "What a lovely evening to be unnoticed.",
          "Finders, keepers.",
        },
      },
    },
    PRIEST = {
      {
        name = "Sheltering Light", spell = 17,
        lines = {
          "Be shielded.",
          "Light, hold fast around you.",
          "Lean on me. I will not waver.",
          "A little protection never hurt.",
          "Peace be with you, {target.name}.",
        },
      },
      {
        name = "Gentle Mending", spell = 139,
        lines = {
          "Breathe. It is mending.",
          "Slowly now. Slowly.",
          "Rest easy, the worst has passed.",
          "Mend, and mend again.",
          "Patience. Healing takes its time.",
        },
      },
      {
        name = "Return to Us", spell = 2006,
        lines = {
          "Come back to us.",
          "It is not your time. Rise.",
          "Wake, friend. Your road goes on.",
          "Gently, gently. You are safe.",
          "A second breath is a gift.",
        },
      },
    },
    SHAMAN = {
      {
        name = "Sky Fury", spell = 403,
        lines = {
          "Hear the thunder!",
          "The sky answers me!",
          "Let the storm speak.",
          "Lightning knows its mark.",
          "Spirits, lend me your fire.",
        },
      },
      {
        name = "Tide of Mending", spell = 331,
        lines = {
          "Let the waters mend you.",
          "Flow through, and heal.",
          "Spirits of the tide, be kind.",
          "Feel the current carry the pain away.",
          "Rest in the calm.",
        },
      },
      {
        name = "Wolf Spirit", spell = 2645,
        lines = {
          "Run with the spirit of the wolf!",
          "Four feet are better than two.",
          "The wild road is open.",
          "Swift as a shadow on the hill.",
          "Follow me, if you can keep up.",
        },
      },
    },
    MAGE = {
      {
        name = "Flame in Hand", spell = 133,
        lines = {
          "Burn bright!",
          "A little spark goes a long way.",
          "Fire answers the willing.",
          "Mind the heat.",
          "One small flame, one big problem.",
        },
      },
      {
        name = "A Step Away", spell = 1953,
        lines = {
          "Not where I was a moment ago.",
          "A blink, and the view is better.",
          "Distance is just a suggestion.",
          "Here, then there.",
          "Hold on, I will be right over there.",
        },
      },
      {
        name = "A Small Transformation", spell = 118,
        lines = {
          "You will feel much better as a sheep.",
          "A change of scenery for you.",
          "Do hold still. This will be brief.",
          "Everyone deserves a new perspective.",
          "Do not worry, it wears off.",
        },
      },
    },
    WARLOCK = {
      {
        name = "Shadow Gift", spell = 686,
        lines = {
          "The dark lends a hand.",
          "Shadow, strike true.",
          "A bargain is a bargain.",
          "Feel the weight of it.",
          "Darkness keeps its promises.",
        },
      },
      {
        name = "Whispers in the Dark", spell = 5782,
        lines = {
          "Listen. Did you hear that?",
          "Your own mind will do the rest.",
          "Fear is only imagination with teeth.",
          "Run along now.",
          "The dark whispers your name.",
        },
      },
      {
        name = "A Small Servant", spell = 688,
        lines = {
          "Come, little helper.",
          "Heel, and behave.",
          "You are late. Mischief awaits.",
          "Another set of hands is always welcome.",
          "Do try not to set anything on fire.",
        },
      },
    },
    DRUID = {
      {
        name = "Moonlit Strike", spell = 8921,
        lines = {
          "Moonlight finds you.",
          "The night has its own fire.",
          "Silver and sharp.",
          "Under the moon, nothing hides.",
          "Let the sky speak.",
        },
      },
      {
        name = "Growing Things", spell = 774,
        lines = {
          "Grow strong, little one.",
          "Let the green carry you.",
          "Roots hold, leaves heal.",
          "Seasons turn, and so do wounds.",
          "Breathe with the forest.",
        },
      },
      {
        name = "Wild Blessing", spell = 1126,
        lines = {
          "May the wild walk with you.",
          "Take the strength of the grove.",
          "Stronger roots, steadier steps.",
          "The world is on your side today.",
          "Go well, {target.name}.",
        },
      },
    },
    DEATHKNIGHT = {
      {
        name = "Pulled Close", spell = 49576,
        lines = {
          "Come here.",
          "There is no leaving.",
          "Closer. I insist.",
          "Cold hands, firm grip.",
          "You are not going anywhere.",
        },
      },
      {
        name = "Cold Resolve", spell = 48707,
        lines = {
          "Nothing will touch me.",
          "Cold keeps the spark away.",
          "Let it break on me.",
          "I stand untouched.",
          "Try me. I do not bend.",
        },
      },
      {
        name = "Grim Ground", spell = 43265,
        lines = {
          "This ground is mine.",
          "Stay and see what grows.",
          "The earth remembers.",
          "Step carefully, now.",
          "Death walks here.",
        },
      },
    },
    MONK = {
      {
        name = "Open Palm", spell = 100780,
        lines = {
          "Breathe, strike, breathe.",
          "A calm hand is a quick hand.",
          "Balance in all things.",
          "Gently, and then not so gently.",
          "The path is straight. Walk it.",
        },
      },
      {
        name = "Tumbling Step", spell = 109132,
        lines = {
          "Over and onward!",
          "Roll with it.",
          "Never fight the ground.",
          "Head over heels and back again.",
          "Keep moving, keep light.",
        },
      },
      {
        name = "Calm Breath", spell = 116670,
        lines = {
          "Let the breath carry the hurt.",
          "Be still. Be mended.",
          "Peace in, pain out.",
          "Slow and easy.",
          "You are well, {target.name}.",
        },
      },
    },
    DEMONHUNTER = {
      {
        name = "Burning Dash", spell = 195072,
        lines = {
          "Out of my way!",
          "Faster than a heartbeat!",
          "Fire at my heels!",
          "No time to waste!",
          "Straight through!",
        },
      },
      {
        name = "Sharpened Sight", spell = 188501,
        lines = {
          "Nothing escapes my sight.",
          "See what the dark hides.",
          "I see you, even there.",
          "Eyes open. All of them.",
          "The hidden always shows itself.",
        },
      },
      {
        name = "Wreathed in Fire", spell = 258920,
        lines = {
          "Stay back. I burn.",
          "Let the flames speak.",
          "A halo of embers.",
          "Come closer. See what happens.",
          "No one gets near.",
        },
      },
    },
    EVOKER = {
      {
        name = "Ember and Leaf", spell = 361469,
        lines = {
          "Fire to harm, flame to mend.",
          "A spark of life.",
          "One breath, one burst.",
          "Warm and bright, as I intended.",
          "A little flame for a little light.",
        },
      },
      {
        name = "Lifted on Wing", spell = 358267,
        lines = {
          "Up we go.",
          "Nothing like a view from above.",
          "The wind is a good friend.",
          "Hover a moment and take it in.",
          "Wings out. Steady now.",
        },
      },
      {
        name = "Azure Edge", spell = 362969,
        lines = {
          "A clean cut of blue.",
          "Quick, sharp, and gone.",
          "Strike like a falling star.",
          "A blade of the sky.",
          "Swift as the tide.",
        },
      },
    },
  },
}
