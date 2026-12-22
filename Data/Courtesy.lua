local _, ns = ...

-- The buffs each class can put on somebody else, for returning a favour (Core/Favours.lua) and for
-- asking for one. Ids from Manners by Sacha (MIT licence, github.com/fpsacha/Manners, Buffs.lua),
-- one list for every client: a spell this client does not have is simply not known, and is
-- skipped. Each class's list is in the order a favour is returned: the first one known.
--   id        the spell cast. On Classic Era and Burning Crusade the first rank: the macro casts
--             by name, so the game picks the best rank the player knows.
--   selfCast  cast with no target: it reaches the caster's party (a shout).
--   manaOnly  of no use to somebody with no mana bar.
--   clients   only on these clients (Client.flavor): elsewhere the spell is no buff for others.
ns.Data = ns.Data or {}
ns.Data.Courtesy = {
  MAGE = { { id = 1459, manaOnly = true } },                          -- Arcane Intellect / Brilliance
  PRIEST = { { id = 21562 }, { id = 1243 }, { id = 14752, manaOnly = true } },  -- Fortitude, Divine Spirit
  DRUID = { { id = 1126 } },                                          -- Mark of the Wild
  PALADIN = { { id = 20217 }, { id = 19740 }, { id = 19742, manaOnly = true } },  -- Kings, Might, Wisdom
  SHAMAN = { { id = 462854 } },                                       -- Skyfury
  EVOKER = { { id = 364342 } },                                       -- Blessing of the Bronze
  MONK = { { id = 115921 } },                                         -- Legacy of the Emperor
  WARLOCK = { { id = 109773 }, { id = 5697 } },                       -- Dark Intent, Unending Breath
  WARRIOR = { { id = 6673, selfCast = true } },                       -- Battle Shout
  -- Horn of Winter is a party buff on Wrath and Mists; on Retail it only gives runes and power.
  DEATHKNIGHT = { { id = 57330, selfCast = true, clients = { wrath = true, mop = true } } },
}

-- A paladin's blessings (Classic Era, Burning Crusade, Mists), and the one each class is offered
-- first until the paladin picks another on the Favours page: Might for those who fight with
-- weapons, Wisdom for those who live by mana. Kings, where known, is offered to a class with no
-- pick only after these.
ns.Data.Blessings = {
  spells = { 19740, 19742, 20217, 1038, 19977, 20911 },   -- Might, Wisdom, Kings, Salvation, Light, Sanctuary
  MIGHT = 19740, WISDOM = 19742,
  classes = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN", "MAGE", "WARLOCK",
    "MONK", "DRUID", "DEMONHUNTER", "EVOKER" },
  wisdom = { PALADIN = true, PRIEST = true, SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true, EVOKER = true },
}
