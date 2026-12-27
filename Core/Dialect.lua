local _, ns = ...

-- Per-voice speech dialects. Mummer sends lines straight to chat, so addons that rewrite the
-- edit box as you type do not see them. This module dialects a line after variables are resolved,
-- just before it is sent, and can also borrow a translator from a dialect addon when one is present.
-- The built-in dictionaries are ours (no addon code is copied). Lua 5.1 only.
local Dialect = {}

local MAX_TEXT = 255

-- Each dialect has its label's locale key and its replacements, all plain text (never Lua patterns):
--   words     whole words and phrases; keys lowercase, values keep their casing for capitalized input
--   patterns  substrings replaced where no letter touches them, after the words
--   sounds    { from, to } letter sounds, replaced inside words (names are left alone)
--   starts    { from, to } sounds replaced only at the start of a long word (see START_MIN)
--   interject a saying the dialect adds to a line now and then (see interject)
local DIALECTS = {
  none = { key = "DIALECT_NONE", words = {}, patterns = {} },
  custom = { key = "DIALECT_custom", words = {}, patterns = {} },   -- the voice's own dictionary (see Dialect.apply)
  troll = { key = "DIALECT_troll",
    words = {
      ["you"] = "ya", ["your"] = "ya", ["yours"] = "ya's", ["friend"] = "bruddah", ["friends"] = "bruddahs",
      ["man"] = "mon", ["woman"] = "sistah", ["girl"] = "lil' one", ["boy"] = "lil' one",
      ["hello"] = "howzit", ["hi"] = "howzit", ["goodbye"] = "later, mon", ["yes"] = "yeah, mon",
      ["no"] = "nuttin' doing", ["is"] = "be", ["are"] = "be", ["am"] = "be", ["was"] = "be done",
      ["the"] = "da", ["that"] = "dat", ["this"] = "dis", ["these"] = "dese", ["those"] = "dose",
      ["them"] = "dem", ["there"] = "dere", ["with"] = "wit'", ["my"] = "me", ["not"] = "ain't",
      ["walked"] = "walkin'",
      ["thank you"] = "t'anks, mon", ["how are you"] = "howzit be goin'", ["how is it going"] = "howzit be goin'",
      ["of course"] = "of course, mon", ["you are welcome"] = "anytime, mon", ["good morning"] = "good mornin', mon",
      ["good evening"] = "good evenin', mon", ["see you"] = "see ya", ["let's go"] = "let's roll",
      ["ah"] = "ah", ["oh"] = "oh", ["well"] = "well, mon", ["now"] = "now, mon", ["here"] = "here, mon",
      ["come"] = "come on", ["go"] = "go on", ["look"] = "look here", ["listen"] = "listen up",
      ["wait"] = "hold on", ["stop"] = "hold up", ["help"] = "help a bruddah out", ["please"] = "do me a solid",
      ["good"] = "good, good", ["bad"] = "bad news", ["fine"] = "feelin' fine", ["great"] = "mighty fine",
      ["okay"] = "alright, mon", ["right"] = "right on", ["wrong"] = "wrong, mon", ["quick"] = "quick-quick",
      ["fast"] = "swift", ["slow"] = "easy-easy", ["easy"] = "easy like Sunday", ["hard"] = "tough-goin'",
      ["old"] = "old as da hills", ["young"] = "young one", ["big"] = "big-big", ["small"] = "lil'",
      ["new"] = "brand-new", ["happy"] = "feelin' fine", ["sad"] = "down in da dumps", ["angry"] = "hot under da collar",
      ["scared"] = "shakin' in me boots", ["hungry"] = "hungry like a raptor", ["thirsty"] = "dry as da Barrens",
      ["tired"] = "beat down tired", ["night"] = "dark-time", ["day"] = "day-time", ["sun"] = "da big lamp",
      ["moon"] = "da night lamp", ["rain"] = "sky-water", ["fire"] = "da flame", ["water"] = "da wet stuff",
      ["food"] = "chow", ["bread"] = "travel bread", ["meat"] = "roast meat", ["drink"] = "grog",
      ["ale"] = "grog", ["beer"] = "grog", ["gold"] = "shiny coin", ["coin"] = "coin", ["price"] = "da price",
      ["deal"] = "da deal", ["bargain"] = "good bargain", ["shop"] = "trade stall", ["home"] = "home ground",
      ["house"] = "hut", ["village"] = "da village", ["city"] = "da big city", ["road"] = "da dusty road",
      ["path"] = "da trail", ["forest"] = "da jungle green", ["jungle"] = "da jungle", ["mountain"] = "da big rock",
      ["river"] = "da river run", ["sea"] = "da big water", ["ocean"] = "da endless water",
      ["friendship"] = "bruddah-hood", ["enemy"] = "da foe", ["enemies"] = "da foes", ["war"] = "da war-dance",
      ["battle"] = "da scrap", ["weapon"] = "me trusty stick", ["sword"] = "da slicer", ["shield"] = "da blocker",
      ["magic"] = "da mojo", ["spirit"] = "da spirit", ["spirits"] = "da spirits", ["soul"] = "da soul",
      ["god"] = "da loa", ["gods"] = "da loa", ["life"] = "dis life", ["live"] = "be livin'", ["living"] = "breathin'",
      ["people"] = "da peoples", ["person"] = "one",
      ["child"] = "lil' one", ["children"] = "da lil' ones", ["baby"] = "lil' one", ["mother"] = "mudda",
      ["father"] = "fadda", ["brother"] = "bruddah", ["sister"] = "sistah", ["family"] = "da kin",
      ["tribe"] = "da tribe", ["chief"] = "da chief", ["king"] = "da big chief", ["queen"] = "da big sistah",
      ["warrior"] = "da fighter", ["hunter"] = "da tracker", ["priest"] = "da word-sayer", ["shaman"] = "da loa-talker",
      ["doctor"] = "da patcher", ["witch"] = "da hexer", ["witch doctor"] = "da hex-doctor",
      ["maybe"] = "maybe-maybe", ["never"] = "neva eva",
      ["always"] = "always, mon", ["today"] = "dis day", ["tomorrow"] = "next day",
      ["later"] = "later, mon", ["soon"] = "real soon",
      ["where"] = "whe' at", ["when"] = "when den", ["why"] = "why fa'",
      ["because"] = "cause", ["so"] = "so den", ["but"] = "but, mon", ["or"] = "or maybe",
      ["very"] = "real", ["really"] = "for real", ["much"] = "plenty", ["many"] = "plenty-plenty",
      ["little"] = "lil'", ["bit"] = "lil' bit", ["back"] = "back again", ["again"] = "one more time",
      ["away"] = "far away", ["near"] = "close by", ["far"] = "far-far", ["up"] = "up high", ["down"] = "down low",
      ["in"] = "in", ["on"] = "on", ["at"] = "at", ["to"] = "to", ["from"] = "from", ["for"] = "fa'",
      ["about"] = "bout", ["over"] = "ova", ["under"] = "underneath", ["before"] = "befo'", ["after"] = "afta'",
      ["between"] = "between", ["through"] = "thru", ["around"] = "round", ["across"] = "cross",
      ["money"] = "coin", ["kill"] = "send", ["dead"] = "gone to Bwonsamdi", ["death"] = "da crossing",
      ["thank"] = "t'anks", ["thanks"] = "t'anks", ["sorry"] = "my bad, mon",
      ["afraid"] = "skittish", ["hurry"] = "hustle",
      ["strong"] = "tough", ["smart"] = "clever one", ["fool"] = "t'ing what got no sense",
      ["fight"] = "scrap", ["fighting"] = "scrappin'", ["run"] = "hustle", ["walking"] = "walkin'",
      ["don't"] = "don't ya", ["can't"] = "can't, mon", ["won't"] = "won't, mon", ["isn't"] = "ain't",
      ["aren't"] = "ain't", ["wasn't"] = "be done gone", ["couldn't"] = "couldn't, mon", ["wouldn't"] = "wouldn't, mon",
      ["shouldn't"] = "shouldn't, mon", ["didn't"] = "didn't, mon", ["doesn't"] = "don't", ["haven't"] = "ain't got",
      ["hasn't"] = "ain't got", ["hadn't"] = "had done gone", ["i'm"] = "I be", ["you're"] = "ya be",
      ["he's"] = "he be", ["she's"] = "she be", ["it's"] = "it be", ["we're"] = "we be", ["they're"] = "dey be",
      ["i've"] = "I done", ["we've"] = "we done", ["they'll"] = "dey goin' to", ["he'll"] = "he goin' to",
      ["she'll"] = "she goin' to", ["let's"] = "let's roll, mon", ["that's"] = "dat be", ["what's"] = "what be dat",
      ["there's"] = "dere be", ["here's"] = "here be", ["i"] = "me", ["he"] = "he", ["she"] = "she",
      ["it"] = "it", ["we"] = "we", ["they"] = "dey", ["me"] = "me", ["him"] = "him", ["her"] = "her",
      ["us"] = "us", ["mine"] = "mine, mon", ["hers"] = "hers, mon", ["ours"] = "ours, mon",
      ["theirs"] = "dems", ["have"] = "got", ["has"] = "got", ["had"] = "had done", ["do"] = "be doin'",
      ["does"] = "do", ["did"] = "done did", ["will"] = "goin' to", ["would"] = "would be", ["can"] = "can, mon",
      ["could"] = "could be", ["shall"] = "shall be", ["should"] = "ought to", ["may"] = "may be",
      ["might"] = "might be", ["must"] = "got to", ["get"] = "be gettin'", ["make"] = "be makin'",
      ["take"] = "be takin'", ["know"] = "be knowin'", ["think"] = "be tinkin'", ["want"] = "be wantin'",
      ["use"] = "be usin'", ["find"] = "be findin'", ["give"] = "be givin'", ["tell"] = "be tellin'",
      ["call"] = "be callin'", ["try"] = "be tryin'", ["ask"] = "be askin'", ["need"] = "be needin'",
      ["feel"] = "be feelin'", ["become"] = "be comin'", ["leave"] = "be leavin'", ["put"] = "be puttin'",
      ["mean"] = "be meanin'", ["keep"] = "be keepin'", ["let"] = "let be", ["begin"] = "be beginnin'",
      ["turn"] = "be turnin'", ["show"] = "be showin'", ["hear"] = "be hearin'", ["play"] = "be playin'",
      ["move"] = "be movin'", ["believe"] = "be believin'", ["hold"] = "be holdin'", ["bring"] = "be bringin'",
      ["happen"] = "be happenin'", ["write"] = "be writin'", ["sit"] = "be sittin'", ["stand"] = "be standin'",
      ["lose"] = "be losin'", ["pay"] = "be payin'", ["meet"] = "be meetin'", ["learn"] = "be learnin'",
      ["change"] = "be changin'", ["lead"] = "be leadin'", ["watch"] = "be watchin'", ["follow"] = "be followin'",
      ["create"] = "be creatin'", ["speak"] = "be speakin'", ["read"] = "be readin'", ["spend"] = "be spendin'",
      ["grow"] = "be growin'", ["open"] = "be openin'", ["remember"] = "be rememberin'", ["build"] = "be buildin'",
      ["break"] = "be breakin'", ["save"] = "be savin'", ["send"] = "be sendin'", ["agree"] = "be agreein'",
      ["time"] = "da time", ["year"] = "da year", ["hand"] = "da hand", ["part"] = "da part",
      ["eye"] = "da eye", ["place"] = "da place", ["week"] = "da week", ["case"] = "da case",
      ["point"] = "da point, mon", ["world"] = "da whole world", ["group"] = "da group, mon",
      ["country"] = "da country", ["problem"] = "da problem, mon", ["party"] = "da party, mon",
      ["information"] = "da word, mon", ["parent"] = "da parent",
      ["face"] = "da face", ["level"] = "da level", ["door"] = "da door", ["health"] = "da health",
      ["art"] = "da art", ["history"] = "da old stories", ["result"] = "da result",
      ["morning"] = "da mornin'", ["reason"] = "da reason, mon",
      ["moment"] = "da moment, mon", ["force"] = "da force", ["heart"] = "da heart", ["head"] = "da head",
      ["word"] = "da word", ["business"] = "da business, mon", ["system"] = "da system",
      ["first"] = "first-one", ["last"] = "last-one", ["long"] = "long-long", ["own"] = "own-self",
      ["other"] = "other one", ["high"] = "high up", ["different"] = "different-like",
      ["large"] = "big-big", ["next"] = "next-one", ["early"] = "early-early", ["important"] = "big-big important",
      ["few"] = "a few", ["public"] = "all da peoples", ["same"] = "da same, mon", ["able"] = "able, mon",
      ["half"] = "half-way", ["full"] = "full-full", ["sure"] = "for sure, mon", ["clear"] = "clear as day",
      ["possible"] = "might be possible", ["whole"] = "da whole-one", ["free"] = "free-free",
      ["true"] = "true-true, mon", ["real"] = "for real, mon", ["safe"] = "safe and sound",
      ["dark"] = "dark as night", ["light"] = "bright light", ["often"] = "often, mon",
      ["sometimes"] = "sometimes, mon", ["just"] = "just, mon", ["only"] = "only, mon",
      ["even"] = "even, mon", ["also"] = "also, mon", ["still"] = "still yet, mon", ["already"] = "already done",
      ["yet"] = "yet, mon", ["almost"] = "almost-almost", ["enough"] = "plenty enough, mon",
      ["quite"] = "right quite, mon", ["rather"] = "rather, mon", ["together"] = "all together, mon",
      ["alone"] = "all alone, mon", ["i don't know"] = "me no know, mon", ["let me know"] = "tell me, mon",
      ["by the way"] = "by da way, mon", ["never mind"] = "neva mind, mon", ["well done"] = "well done, mon",
      ["good luck"] = "good luck, mon. De loa watch ya", ["see you later"] = "catch ya next time, mon",
    },
    patterns = {
      ["ing "] = "in' ", ["ing"] = "in'", ["and"] = "an'", ["ever"] = "eva", ["over"] = "ova",
      ["never"] = "neva", ["brother"] = "bruddah", ["sister"] = "sistah", ["where"] = "whe'",
    },
    sounds = { { "th", "d" }, { "ing", "in'" }, { "er", "a" }, { "ou", "u" }, { "wh", "w" }, { "tion", "shun" }, { "ey", "e" } },
  },
  stranglethorn = { key = "DIALECT_stranglethorn",
    -- Jungle troll of Stranglethorn Vale: Gurubashi-flavored patois. Gruffer than Darkspear,
    -- steeped in voodoo and hexes, with the jungle itself in every sentence.
    words = {
      ["hello"] = "howzit, mon", ["hi"] = "howzit dere, mon", ["friend"] = "bruddah", ["friends"] = "bruddahs",
      ["man"] = "mon", ["woman"] = "sistah", ["girl"] = "lil' one", ["boy"] = "lil' one",
      ["goodbye"] = "later, mon", ["see you later"] = "be seein' ya, mon", ["yes"] = "yeah, yeah", ["no"] = "nuttin' doin'",
      ["is"] = "be", ["are"] = "be", ["am"] = "be", ["was"] = "be done", ["were"] = "be done",
      ["the"] = "da", ["that"] = "dat", ["this"] = "dis", ["these"] = "dese", ["those"] = "dose",
      ["them"] = "dem", ["they"] = "dey", ["there"] = "dere", ["with"] = "wit'", ["my"] = "me",
      ["your"] = "ya", ["you"] = "ya", ["yours"] = "ya's", ["not"] = "ain't", ["never"] = "neva",
      ["money"] = "shiny coin", ["gold"] = "shiny coin", ["kill"] = "send to da spirits",
      ["dead"] = "gone to da spirits", ["death"] = "da crossing-over", ["die"] = "cross over",
      ["please"] = "do me a favor, mon", ["thank"] = "t'anks, mon", ["thanks"] = "t'anks, mon",
      ["thank you"] = "t'anks, mon. De loa bless ya", ["sorry"] = "my bad, mon",
      ["good morning"] = "good mornin' from da jungle, mon",
      ["good evening"] = "good evenin', mon", ["how are you"] = "howzit be goin', mon",
      ["of course"] = "of course, mon", ["let's go"] = "let's roll into da green, mon",
      ["come on"] = "come on, mon", ["wait"] = "hold up, mon", ["stop"] = "hold dere, mon",
      ["listen"] = "open ya ears, mon", ["help"] = "help a bruddah out, mon",
      ["good"] = "good-good", ["bad"] = "rotten bad", ["fine"] = "feelin' fine", ["great"] = "mighty fine, mon",
      ["okay"] = "alright, alright", ["right"] = "dat be right", ["wrong"] = "dat be wrong, mon",
      ["quick"] = "quick-quick, mon", ["fast"] = "swift as da panther", ["slow"] = "slow as da river",
      ["easy"] = "easy-easy, mon", ["hard"] = "tough-goin', mon", ["strong"] = "strong as a gorilla",
      ["weak"] = "weak as a bracken leaf", ["big"] = "big-big", ["small"] = "lil' bitty",
      ["old"] = "old as da jungle itself", ["young"] = "young blood", ["happy"] = "feelin' fine, mon",
      ["sad"] = "heavy-hearted", ["angry"] = "hot as da jungle sun", ["afraid"] = "shakin' like a leaf",
      ["hungry"] = "hungry as a raptor", ["thirsty"] = "dry as da savannah", ["tired"] = "beat down tired, mon",
      ["night"] = "dark-time in da jungle", ["day"] = "day-time", ["sun"] = "da big yellow lamp",
      ["moon"] = "da moon-lamp", ["rain"] = "jungle rain", ["storm"] = "da sky-spirits fightin'",
      ["fire"] = "da flame", ["water"] = "da river-water", ["food"] = "jungle chow", ["bread"] = "travel bread",
      ["meat"] = "roasted jungle meat", ["drink"] = "rum", ["ale"] = "jungle rum", ["beer"] = "jungle rum",
      ["rum"] = "rum", ["coin"] = "shiny coin", ["price"] = "da price, mon", ["deal"] = "da voodoo deal",
      ["bargain"] = "a blood-bargain", ["shop"] = "trade hut", ["home"] = "home jungle", ["house"] = "da hut",
      ["village"] = "da village", ["city"] = "da big stone city", ["road"] = "da jungle trail",
      ["path"] = "da trail", ["forest"] = "da deep green", ["jungle"] = "da jungle, mon",
      ["mountain"] = "da big stone", ["river"] = "da river run", ["sea"] = "da big water",
      ["tree"] = "da great tree", ["trees"] = "da trees", ["leaf"] = "da leaf", ["vine"] = "da strangler vine",
      ["flower"] = "da jungle flower", ["snake"] = "da slither-one", ["tiger"] = "da striped hunter",
      ["raptor"] = "da snapper", ["gorilla"] = "da great ape", ["panther"] = "da night hunter",
      ["friendship"] = "bruddah-hood", ["enemy"] = "da foe", ["enemies"] = "da foes",
      ["war"] = "da war-drummin'", ["battle"] = "da scrap", ["fight"] = "da scrap", ["fighting"] = "scrappin'",
      ["weapon"] = "me spear", ["spear"] = "me spear", ["sword"] = "da slicer", ["shield"] = "da blocker",
      ["axe"] = "da chopper", ["bow"] = "da bow", ["arrow"] = "da arrow", ["magic"] = "da mojo",
      ["voodoo"] = "da voodoo", ["hex"] = "da hex", ["curse"] = "da curse", ["spirit"] = "da spirit",
      ["spirits"] = "da spirits", ["soul"] = "da soul", ["loa"] = "de loa", ["gods"] = "da loa",
      ["god"] = "de loa", ["goddess"] = "de loa sistah", ["life"] = "dis jungle life", ["live"] = "be livin'",
      ["living"] = "breathin'", ["people"] = "da peoples", ["person"] = "one mon", ["child"] = "lil' one",
      ["children"] = "da lil' ones", ["baby"] = "lil' one", ["mother"] = "mudda", ["father"] = "fadda",
      ["brother"] = "bruddah", ["sister"] = "sistah", ["family"] = "da kin", ["tribe"] = "da tribe",
      ["chief"] = "da big chief", ["king"] = "da jungle king", ["queen"] = "da jungle queen",
      ["warrior"] = "da jungle fighter", ["hunter"] = "da tracker", ["priest"] = "da voodoo-talkin' mon",
      ["shaman"] = "da spirit-walker", ["witch"] = "da hexer", ["witch doctor"] = "da witch-doctor",
      ["voodoo priest"] = "da witch-doctor", ["medicine"] = "da medicine", ["healer"] = "da patcher",
      ["maybe"] = "maybe-maybe, mon", ["always"] = "always, mon", ["today"] = "dis day, mon",
      ["tomorrow"] = "next day, mon", ["later"] = "later, mon", ["soon"] = "real soon, mon",
      ["now"] = "right now, mon", ["here"] = "right here in da jungle, mon", ["where"] = "whe' at, mon",
      ["when"] = "when den, mon", ["why"] = "why fa', mon", ["because"] = "cause, mon", ["so"] = "so den, mon",
      ["but"] = "but, mon", ["or"] = "or maybe, mon", ["very"] = "real", ["really"] = "for real, mon",
      ["much"] = "plenty, mon", ["many"] = "plenty-plenty, mon", ["little"] = "lil'", ["bit"] = "lil' bit",
      ["back"] = "back again, mon", ["again"] = "one more time, mon", ["away"] = "far away in da green",
      ["near"] = "close by, mon", ["far"] = "far-far into da jungle", ["up"] = "up in da canopy",
      ["down"] = "down low, mon", ["in"] = "in", ["on"] = "on", ["at"] = "at", ["to"] = "to, mon",
      ["from"] = "from", ["for"] = "fa'", ["about"] = "bout", ["over"] = "ova", ["under"] = "underneath",
      ["before"] = "befo'", ["after"] = "afta'", ["between"] = "between", ["through"] = "thru",
      ["around"] = "round", ["across"] = "cross", ["go"] = "go on, mon", ["come"] = "come here, mon",
      ["walk"] = "be walkin'", ["run"] = "be runnin'", ["running"] = "runnin' wild", ["jump"] = "be leapin'",
      ["climb"] = "be climbin'", ["swim"] = "be swimmin'", ["eat"] = "be eatin'",
      ["sleep"] = "be sleepin'", ["dream"] = "be dreamin'", ["talk"] = "be talkin'", ["speak"] = "be speakin'",
      ["say"] = "be sayin'", ["tell"] = "be tellin'", ["ask"] = "be askin'", ["answer"] = "be answerin'",
      ["know"] = "knowin'", ["think"] = "be tinkin'", ["see"] = "be seein'", ["look"] = "be lookin'",
      ["hear"] = "be hearin'", ["feel"] = "be feelin'", ["smell"] = "be smellin'", ["taste"] = "be tastin'",
      ["touch"] = "be touchin'", ["love"] = "be lovin'", ["hate"] = "be hatin'", ["like"] = "be likin'",
      ["want"] = "be wantin'", ["need"] = "be needin'", ["take"] = "be takin'", ["give"] = "be givin'",
      ["make"] = "be makin'", ["do"] = "be doin'", ["work"] = "be workin'", ["play"] = "be playin'",
      ["dance"] = "be dancin'", ["sing"] = "be singin'", ["drum"] = "da drum", ["drums"] = "da war-drums",
      ["blood"] = "da blood", ["bone"] = "da bone", ["bones"] = "da bones", ["skull"] = "da skull",
      ["heart"] = "da heart", ["eye"] = "da eye", ["eyes"] = "da eyes",
    },
    patterns = {
      ["ing "] = "in' ", ["ing"] = "in'", ["and"] = "an'", ["ever"] = "eva", ["over"] = "ova",
      ["never"] = "neva", ["brother"] = "bruddah", ["sister"] = "sistah", ["where"] = "whe'",
      ["stranglethorn"] = "Stranglethorn", ["jungle"] = "da jungle",
    },
    sounds = { { "th", "d" }, { "ing", "in'" }, { "er", "a" }, { "ou", "u" }, { "wh", "w" }, { "tion", "shun" }, { "ey", "e" }, { "ng", "n'" } },
  },
  dwarf = { key = "DIALECT_dwarf",
    words = {
      ["hello"] = "hoi", ["hi"] = "hoi", ["friend"] = "lad", ["friends"] = "lads", ["man"] = "lad",
      ["boy"] = "lass", ["girl"] = "lass", ["yes"] = "aye", ["no"] = "nah", ["really"] = "verily",
      ["very"] = "verily", ["please"] = "if ye please", ["thanks"] = "much obliged", ["thank"] = "obliged",
      ["money"] = "coin", ["work"] = "craft", ["strong"] = "stout", ["angry"] = "fit to be tied",
      ["hello there"] = "hoi, lad", ["my"] = "me", ["your"] = "yer", ["you"] = "ye", ["yours"] = "yers",
      ["is"] = "is", ["are"] = "are", ["the"] = "th'", ["of"] = "o'", ["with"] = "wi'",
      ["good morning"] = "good mornin', lad", ["thank you"] = "much obliged, lad", ["of course"] = "aye, of course",
      ["let's go"] = "let's be off", ["come on"] = "come along", ["wait"] = "hold on a tick", ["stop"] = "hold there",
      ["look"] = "look here", ["listen"] = "listen well, lad", ["good"] = "good an' stout", ["bad"] = "poor stuff",
      ["happy"] = "merry as ale", ["sad"] = "downcast", ["old"] = "old as the hills",
      ["young"] = "young'un", ["big"] = "great big", ["small"] = "wee", ["fast"] = "swift as an axe fall",
      ["slow"] = "slow as stone", ["hard"] = "tough as iron", ["easy"] = "easy as pie",
      ["gold"] = "gold coin", ["price"] = "the price o' it", ["deal"] = "a fair deal",
      ["home"] = "home hall", ["house"] = "stronghold", ["mountain"] = "the mountain", ["forge"] = "the forge",
      ["ale"] = "good ale", ["beer"] = "good beer", ["food"] = "hearty food", ["bread"] = "hearth bread",
      ["meat"] = "roast meat", ["brother"] = "brother", ["sister"] = "sister", ["mother"] = "me ma",
      ["father"] = "me da", ["family"] = "kin", ["clan"] = "clan", ["king"] = "king", ["queen"] = "queen",
      ["warrior"] = "warrior", ["battle"] = "battle", ["fight"] = "fight", ["enemy"] = "foe",
      ["sword"] = "me axe", ["axe"] = "me axe", ["shield"] = "me shield", ["hammer"] = "me hammer",
      ["stone"] = "stone", ["iron"] = "iron", ["steel"] = "steel", ["fire"] = "forge-fire", ["flame"] = "flame",
      ["today"] = "this day", ["tomorrow"] = "the morrow", ["now"] = "right now", ["later"] = "later, lad",
      ["here"] = "here, lad", ["there"] = "over there", ["lad"] = "lad", ["lass"] = "lass",
      ["don't"] = "dinnae", ["can't"] = "cannae", ["won't"] = "winnae", ["isn't"] = "isnae", ["aren't"] = "arennae",
      ["wasn't"] = "wasnae", ["couldn't"] = "couldnae", ["wouldn't"] = "wouldnae", ["didn't"] = "didnae",
      ["doesn't"] = "doesnae", ["haven't"] = "havnae", ["i'm"] = "I'm", ["you're"] = "ye be", ["he's"] = "he be",
      ["she's"] = "she be", ["it's"] = "it be", ["we're"] = "we be", ["they're"] = "they be", ["let's"] = "let's go, lad",
      ["that's"] = "that's that", ["what's"] = "what be that", ["there's"] = "there be", ["i"] = "I",
      ["he"] = "he", ["she"] = "she", ["it"] = "it", ["we"] = "we", ["they"] = "they", ["me"] = "me",
      ["him"] = "him", ["her"] = "her", ["us"] = "us", ["them"] = "them", ["mine"] = "mine, lad",
      ["have"] = "have", ["has"] = "has", ["had"] = "had", ["do"] = "do", ["does"] = "does", ["did"] = "did",
      ["will"] = "will", ["would"] = "would", ["can"] = "can", ["could"] = "could", ["shall"] = "shall",
      ["should"] = "should", ["may"] = "may", ["might"] = "might", ["must"] = "must",
      ["get"] = "gettin'", ["make"] = "makin'", ["take"] = "takin'", ["see"] = "seein'", ["know"] = "knowin'",
      ["think"] = "thinkin'", ["want"] = "wantin'", ["use"] = "usin'", ["find"] = "findin'",
      ["give"] = "givin'", ["tell"] = "tellin'", ["call"] = "callin'", ["try"] = "tryin'", ["ask"] = "askin'",
      ["need"] = "needin'", ["feel"] = "feelin'", ["leave"] = "leavin'", ["put"] = "puttin'", ["keep"] = "keepin'",
      ["let"] = "lettin'", ["begin"] = "beginnin'", ["help"] = "helpin'", ["talk"] = "talkin'", ["turn"] = "turnin'",
      ["start"] = "startin'", ["show"] = "showin'", ["hear"] = "hearin'", ["play"] = "playin'", ["run"] = "runnin'",
      ["move"] = "movin'", ["live"] = "livin'", ["hold"] = "holdin'", ["bring"] = "bringin'", ["write"] = "writin'",
      ["sit"] = "sittin'", ["stand"] = "standin'", ["pay"] = "payin'", ["meet"] = "meetin'", ["learn"] = "learnin'",
      ["change"] = "changin'", ["lead"] = "leadin'", ["watch"] = "watchin'", ["follow"] = "followin'",
      ["speak"] = "speakin'", ["read"] = "readin'", ["spend"] = "spendin'", ["grow"] = "growin'",
      ["open"] = "openin'", ["walk"] = "walkin'", ["remember"] = "rememberin'", ["build"] = "buildin'",
      ["break"] = "breakin'", ["save"] = "savin'", ["send"] = "sendin'", ["time"] = "time, lad",
      ["year"] = "the year", ["hand"] = "me hand", ["part"] = "that part", ["eye"] = "me eye",
      ["place"] = "that place", ["week"] = "the week", ["point"] = "the point, lad", ["world"] = "the world",
      ["group"] = "that group", ["country"] = "the country", ["problem"] = "that problem, lad",
      ["party"] = "that party", ["information"] = "word on it, lad", ["face"] = "me face", ["door"] = "the door",
      ["health"] = "health, lad", ["person"] = "that one", ["art"] = "the craft", ["history"] = "old tales",
      ["result"] = "the result", ["morning"] = "the mornin'", ["reason"] = "the reason, lad",
      ["moment"] = "that moment", ["force"] = "force, lad", ["heart"] = "me heart", ["head"] = "me head",
      ["word"] = "that word", ["business"] = "honest business", ["system"] = "the system",
      ["first"] = "first of all", ["last"] = "last of all", ["long"] = "long enough", ["own"] = "me own",
      ["other"] = "that other one", ["right"] = "right enough", ["better"] = "better by far",
      ["high"] = "high up", ["different"] = "different like", ["large"] = "great big", ["next"] = "the next one",
      ["early"] = "bright and early", ["important"] = "mighty important", ["few"] = "a few, lad",
      ["public"] = "all folk", ["same"] = "the same, lad", ["able"] = "able enough", ["half"] = "halfway",
      ["full"] = "full to the brim", ["sure"] = "sure enough", ["clear"] = "clear as day", ["possible"] = "possible enough",
      ["whole"] = "the whole of it", ["free"] = "free as the wind", ["true"] = "true enough, lad",
      ["real"] = "real enough", ["safe"] = "safe and sound", ["dark"] = "dark as a mine", ["light"] = "bright light",
      ["often"] = "often enough", ["sometimes"] = "sometimes, lad", ["just"] = "just so, lad",
      ["only"] = "only that", ["even"] = "even so", ["also"] = "and also", ["still"] = "still, lad",
      ["already"] = "already done", ["yet"] = "yet, lad", ["almost"] = "almost there", ["enough"] = "plenty enough",
      ["quite"] = "quite rightly", ["rather"] = "rather a lot", ["together"] = "all together, lad",
      ["alone"] = "all alone, lad", ["i don't know"] = "I dinnae ken, lad", ["let me know"] = "tell us, lad",
      ["by the way"] = "by the by, lad", ["never mind"] = "never mind it, lad", ["well done"] = "well done, lad",
      ["good luck"] = "good luck to ye, lad", ["see you later"] = "see ye later, lad",
    },
    patterns = { ["by my beard"] = "by me beard", ["and"] = "an'", ["ever"] = "iver", ["iron"] = "iron" },
    sounds = { { "ing", "in'" }, { "our", "oor" }, { "and", "an'" }, { "wh", "w" } },
  },
  orc = { key = "DIALECT_orc",
    words = {
      ["hello"] = "lok'tar", ["hi"] = "lok'tar", ["friend"] = "brother", ["friends"] = "brothers",
      ["fight"] = "battle", ["fighting"] = "battling", ["kill"] = "slay", ["enemy"] = "foe",
      ["my"] = "me", ["your"] = "yer", ["you"] = "ya", ["the"] = "da",
      ["good morning"] = "lok'tar, morning", ["thank you"] = "you have my thanks", ["of course"] = "of course, brother",
      ["let's go"] = "to battle", ["come on"] = "come, brother", ["wait"] = "stand fast", ["stop"] = "halt",
      ["look"] = "eyes up", ["listen"] = "hear me, brother", ["bad"] = "weak",
      ["happy"] = "glad", ["sad"] = "sorrowful", ["angry"] = "furious", ["old"] = "old warrior",
      ["young"] = "young blood", ["big"] = "mighty", ["small"] = "small one", ["fast"] = "swift",
      ["price"] = "the price",
      ["home"] = "home ground", ["house"] = "den",
      ["ale"] = "grog", ["beer"] = "ale",
      ["family"] = "blood",
      ["chief"] = "chieftain",
      ["enemies"] = "foes", ["sword"] = "blade",
      ["dead"] = "fallen",
      ["today"] = "this day",
      ["tomorrow"] = "the next dawn",
      ["don't"] = "do not", ["can't"] = "cannot", ["won't"] = "will not", ["isn't"] = "is not", ["aren't"] = "are not",
      ["wasn't"] = "was not", ["couldn't"] = "could not", ["wouldn't"] = "would not", ["didn't"] = "did not",
      ["doesn't"] = "does not", ["haven't"] = "have not", ["i'm"] = "I am", ["you're"] = "you are",
      ["he's"] = "he is", ["she's"] = "she is", ["it's"] = "it is", ["we're"] = "we are", ["they're"] = "they are",
      ["let's"] = "let us", ["that's"] = "that is", ["what's"] = "what is", ["there's"] = "there is",
      ["i"] = "I",
      ["time"] = "time, brother", ["year"] = "the year", ["part"] = "that part",
      ["place"] = "that place", ["week"] = "the week", ["case"] = "that case",
      ["point"] = "the point, brother", ["world"] = "the world", ["group"] = "that group",
      ["country"] = "the country", ["problem"] = "that problem, brother", ["party"] = "that party",
      ["information"] = "word of it, brother", ["door"] = "the door",
      ["person"] = "that one", ["art"] = "the art", ["history"] = "old tales", ["result"] = "the result",
      ["morning"] = "the morning", ["reason"] = "the reason, brother", ["moment"] = "that moment",
      ["word"] = "that word",
      ["business"] = "business, brother", ["system"] = "the system", ["first"] = "first of all",
      ["last"] = "last of all", ["long"] = "long enough", ["other"] = "that other one",
      ["right"] = "right enough", ["high"] = "high up",
      ["large"] = "great", ["next"] = "the next one", ["early"] = "bright and early",
      ["important"] = "mighty important", ["few"] = "a few, brother", ["public"] = "all folk",
      ["same"] = "the same, brother", ["half"] = "halfway",
      ["sure"] = "sure enough", ["clear"] = "clear as day",
      ["whole"] = "the whole of it", ["true"] = "true enough, brother", ["real"] = "real enough",
      ["safe"] = "safe and sound",
      ["often"] = "often, brother", ["sometimes"] = "sometimes, brother", ["just"] = "just so",
      ["only"] = "only that", ["even"] = "even so", ["also"] = "and also", ["still"] = "still, brother",
      ["already"] = "already done", ["yet"] = "yet, brother", ["almost"] = "almost there",
      ["enough"] = "plenty enough", ["quite"] = "quite rightly", ["rather"] = "rather a lot",
      ["together"] = "all together, brother", ["alone"] = "all alone, brother",
      ["i don't know"] = "I do not know, brother", ["let me know"] = "tell me, brother",
      ["by the way"] = "by the way, brother", ["never mind"] = "never mind it, brother",
      ["well done"] = "well done, brother", ["good luck"] = "good luck to you, brother",
      ["see you later"] = "see you later, brother",
    },
    patterns = { ["and"] = "an'", ["ing "] = "in' " },
    sounds = { { "th", "da" }, { "ing", "in'" }, { "and", "an'" } },
  },
  forsaken = { key = "DIALECT_forsaken",
    words = {
      ["hello"] = "well met", ["hi"] = "well met", ["friend"] = "mortal", ["friends"] = "mortals",
      ["yes"] = "indeed", ["no"] = "hardly", ["thank"] = "I am obliged", ["thanks"] = "my thanks",
      ["death"] = "the grave", ["dead"] = "departed", ["kill"] = "reap", ["alive"] = "still breathing",
      ["my"] = "me", ["your"] = "thy", ["you"] = "thou", ["the"] = "th'", ["is"] = "is",
      ["good morning"] = "good morrow, mortal", ["thank you"] = "thou hast my thanks", ["of course"] = "of course, mortal",
      ["let's go"] = "come, unless thou art dead already", ["come on"] = "come, mortal", ["wait"] = "linger a moment",
      ["stop"] = "stay thy hand", ["look"] = "behold", ["listen"] = "hear me, mortal",
      ["good"] = "adequate", ["bad"] = "rotten", ["happy"] = "content, for a dead thing", ["sad"] = "sorrowful",
      ["angry"] = "furious", ["old"] = "ancient", ["young"] = "freshly dead", ["big"] = "hulking",
      ["small"] = "puny", ["fast"] = "swift", ["slow"] = "creaking", ["hard"] = "hardened",
      ["easy"] = "undemanding", ["gold"] = "gold", ["price"] = "the price", ["home"] = "the grave-home",
      ["house"] = "tomb", ["food"] = "the taste of memory", ["bread"] = "bread", ["meat"] = "meat, once warm",
      ["ale"] = "ale, once warm", ["beer"] = "beer, once warm", ["brother"] = "fellow dead",
      ["sister"] = "fellow dead", ["mother"] = "mother", ["father"] = "father", ["family"] = "the departed kin",
      ["king"] = "king", ["queen"] = "queen", ["warrior"] = "still-standing warrior", ["enemy"] = "prey",
      ["sword"] = "the slicer", ["axe"] = "the chopper", ["shield"] = "the lid", ["blood"] = "what I miss",
      ["life"] = "the former arrangement", ["living"] = "breathing",
      ["today"] = "this day", ["tomorrow"] = "another rotation", ["now"] = "now", ["later"] = "in time",
      ["here"] = "here, among the stones", ["there"] = "over there, where the breathing happens",
      ["don't"] = "do not", ["can't"] = "cannot", ["won't"] = "will not", ["isn't"] = "is not",
      ["aren't"] = "are not", ["wasn't"] = "was not", ["couldn't"] = "could not", ["wouldn't"] = "would not",
      ["didn't"] = "did not", ["doesn't"] = "does not", ["haven't"] = "have not", ["i'm"] = "I am",
      ["you're"] = "thou art", ["we're"] = "we are", ["they're"] = "they are", ["let's"] = "let us",
      ["i don't know"] = "I do not know, mortal", ["let me know"] = "tell me, mortal",
      ["by the way"] = "by the way, mortal", ["never mind"] = "never mind it, mortal",
      ["well done"] = "well done, mortal", ["good luck"] = "good luck to thee, mortal",
      ["see you later"] = "until the grave calls, mortal",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er", ["over"] = "o'er" },
    sounds = { { "ing", "in'" }, { "our", "oor" }, { "er", "a" } },
  },
  gnome = { key = "DIALECT_gnome",
    words = {
      ["hello"] = "howdy", ["hi"] = "howdy", ["friend"] = "pal", ["friends"] = "pals",
      ["yes"] = "sure thing", ["no"] = "nope", ["big"] = "gigantic", ["small"] = "compact",
      ["machine"] = "contraption", ["gadget"] = "widget", ["smart"] = "brilliant",
      ["my"] = "me", ["your"] = "yer", ["you"] = "ya", ["is"] = "is",
      ["good morning"] = "morning, pal", ["thank you"] = "thanks a bunch, pal", ["of course"] = "of course, pal",
      ["let's go"] = "let's roll, pal", ["come on"] = "come on, pal", ["wait"] = "hold on a sec",
      ["stop"] = "whoa there", ["look"] = "looky here", ["listen"] = "listen up, pal",
      ["good"] = "swell", ["bad"] = "lousy", ["happy"] = "super-duper", ["sad"] = "down in the dumps",
      ["angry"] = "hot under the collar", ["old"] = "ancient-model", ["young"] = "brand-new model",
      ["fast"] = "zoom-fast", ["slow"] = "slow as molasses", ["hard"] = "tough as rivets",
      ["easy"] = "easy-peasy", ["gold"] = "shiny bits", ["price"] = "the price tag", ["deal"] = "a swell deal",
      ["home"] = "home sweet home", ["house"] = "the little house", ["food"] = "yummy chow",
      ["bread"] = "toast", ["meat"] = "roast", ["ale"] = "fizzy ale", ["beer"] = "bubbly beer",
      ["brother"] = "buddy", ["sister"] = "pal", ["mother"] = "ma", ["father"] = "pa", ["family"] = "the whole gang",
      ["king"] = "big cheese", ["queen"] = "big cheese", ["warrior"] = "fightin' pal",
      ["enemy"] = "bad guy", ["sword"] = "the slicer", ["axe"] = "the chopper", ["shield"] = "the blocker",
      ["bomb"] = "boom-box", ["explosion"] = "big boom", ["invention"] = "new contraption",
      ["today"] = "today", ["tomorrow"] = "tomorrow", ["now"] = "right now", ["later"] = "later, pal",
      ["here"] = "right here", ["there"] = "over there", ["quick"] = "quick-quick", ["wow"] = "wowzers",
      ["cool"] = "super cool", ["awesome"] = "fantastic", ["terrible"] = "awful", ["wonderful"] = "wonderful",
      ["isn't"] = "ain't", ["aren't"] = "ain't", ["i don't know"] = "I dunno, pal",
      ["let me know"] = "tell me, pal", ["by the way"] = "by the way, pal",
      ["never mind"] = "never mind it, pal", ["well done"] = "well done, pal", ["good luck"] = "good luck, pal",
      ["see you later"] = "see ya later, pal",
    },
    patterns = { ["and"] = "an'", ["ing "] = "in' " },
    sounds = { { "ing", "in'" }, { "and", "an'" }, { "th", "t" }, { "er", "a" } },
  },
  elf = { key = "DIALECT_elf",
    words = {
      ["hello"] = "well met", ["hi"] = "well met", ["friend"] = "friend", ["friends"] = "friends",
      ["yes"] = "verily", ["no"] = "nay", ["please"] = "if you would", ["thanks"] = "my gratitude",
      ["fight"] = "battle", ["death"] = "the beyond", ["my"] = "me", ["your"] = "thy", ["you"] = "thou",
      ["good morning"] = "well met this morning", ["thank you"] = "thou hast my gratitude",
      ["of course"] = "of course, friend", ["let's go"] = "let us depart", ["come on"] = "come, friend",
      ["wait"] = "a moment, if thou wouldst", ["stop"] = "stay thy hand", ["look"] = "behold",
      ["listen"] = "lend me thine ear", ["good"] = "good", ["bad"] = "ill", ["happy"] = "glad",
      ["sad"] = "sorrowful", ["angry"] = "wrathful", ["old"] = "ancient", ["young"] = "young",
      ["big"] = "great", ["small"] = "small", ["fast"] = "swift", ["slow"] = "slow",
      ["hard"] = "hard", ["easy"] = "easy", ["gold"] = "gold", ["price"] = "the price",
      ["home"] = "home", ["house"] = "dwelling", ["food"] = "sustenance", ["bread"] = "bread",
      ["meat"] = "meat", ["ale"] = "ale", ["beer"] = "beer", ["brother"] = "friend", ["sister"] = "friend",
      ["mother"] = "mother", ["father"] = "father", ["family"] = "kin", ["king"] = "king", ["queen"] = "queen",
      ["warrior"] = "warrior", ["enemy"] = "foe", ["sword"] = "blade", ["axe"] = "axe", ["shield"] = "shield",
      ["blood"] = "blood", ["life"] = "life", ["living"] = "living", ["dead"] = "fallen",
      ["today"] = "this day", ["tomorrow"] = "the morrow", ["now"] = "now", ["later"] = "in time",
      ["here"] = "here", ["there"] = "there", ["beautiful"] = "fair", ["terrible"] = "dire",
      ["wonderful"] = "marvelous", ["strange"] = "strange", ["dangerous"] = "perilous",
      ["don't"] = "do not", ["can't"] = "cannot", ["won't"] = "will not", ["isn't"] = "is not",
      ["aren't"] = "are not", ["wasn't"] = "was not", ["couldn't"] = "could not", ["wouldn't"] = "would not",
      ["didn't"] = "did not", ["doesn't"] = "does not", ["haven't"] = "have not", ["i'm"] = "I am",
      ["you're"] = "thou art", ["we're"] = "we are", ["they're"] = "they are", ["let's"] = "let us",
      ["i don't know"] = "I do not know, friend", ["let me know"] = "tell me, friend",
      ["by the way"] = "by the way, friend", ["never mind"] = "never mind it, friend",
      ["well done"] = "well done, friend", ["good luck"] = "good fortune to thee, friend",
      ["see you later"] = "until we meet again, friend",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" }, { "and", "an'" } },
  },
  goblin = { key = "DIALECT_goblin",
    words = {
      ["hello"] = "hey, buddy", ["hi"] = "hey, buddy", ["friend"] = "buddy", ["friends"] = "buddies",
      ["yes"] = "yep", ["no"] = "nope", ["money"] = "gold", ["deal"] = "deal", ["business"] = "business",
      ["buy"] = "pick up", ["sell"] = "move", ["expensive"] = "high-priced", ["cheap"] = "a steal",
      ["my"] = "me", ["your"] = "yer", ["you"] = "ya", ["is"] = "is",
      ["good morning"] = "morning, buddy", ["thank you"] = "thanks, buddy", ["of course"] = "of course, buddy",
      ["let's go"] = "let's move, buddy", ["come on"] = "come on, buddy", ["wait"] = "hold up, buddy",
      ["stop"] = "whoa, buddy", ["look"] = "look here, buddy", ["listen"] = "listen up, buddy",
      ["good"] = "good stuff", ["bad"] = "junk", ["happy"] = "thrilled", ["sad"] = "bummed out",
      ["angry"] = "steamed", ["old"] = "used", ["young"] = "brand-new", ["big"] = "huge",
      ["small"] = "little", ["fast"] = "fast fast", ["slow"] = "slow motion", ["hard"] = "tough",
      ["easy"] = "easy money", ["gold"] = "gold", ["profit"] = "profit", ["price"] = "the price",
      ["home"] = "the shop", ["house"] = "the shop", ["food"] = "chow", ["bread"] = "bread",
      ["meat"] = "meat", ["ale"] = "brew", ["beer"] = "brew", ["brother"] = "partner", ["sister"] = "partner",
      ["mother"] = "ma", ["father"] = "pa", ["family"] = "the family biz", ["king"] = "big boss",
      ["queen"] = "big boss", ["warrior"] = "muscle", ["enemy"] = "competition", ["sword"] = "the slicer",
      ["axe"] = "the chopper", ["shield"] = "the blocker", ["bomb"] = "boomstick",
      ["today"] = "today", ["tomorrow"] = "tomorrow", ["now"] = "right now", ["later"] = "later, buddy",
      ["here"] = "right here", ["there"] = "over there", ["quick"] = "quick-quick", ["wow"] = "wowee",
      ["cool"] = "cool beans", ["awesome"] = "the bomb", ["terrible"] = "a rip-off", ["wonderful"] = "fantastic",
      ["trade"] = "trade",
      ["isn't"] = "ain't", ["aren't"] = "ain't", ["i don't know"] = "I dunno, buddy",
      ["let me know"] = "tell me, buddy", ["by the way"] = "by the way, buddy",
      ["never mind"] = "never mind it, buddy", ["well done"] = "well done, buddy",
      ["good luck"] = "good luck, buddy", ["see you later"] = "see ya later, buddy",
    },
    patterns = { ["and"] = "an'", ["ing "] = "in' " },
    sounds = { { "ing", "in'" }, { "and", "an'" }, { "er", "a" }, { "ou", "u" } },
  },
  pirate = { key = "DIALECT_pirate",
    words = {
      ["hello"] = "ahoy", ["hi"] = "ahoy", ["friend"] = "matey", ["friends"] = "mateys",
      ["yes"] = "aye", ["no"] = "nay", ["money"] = "doubloons", ["ship"] = "ship", ["captain"] = "cap'n",
      ["drink"] = "grog", ["kill"] = "send to Davy Jones", ["death"] = "the deep",
      ["my"] = "me", ["your"] = "yer", ["you"] = "ye", ["is"] = "be", ["the"] = "th'",
      ["good morning"] = "ahoy this morning, matey", ["thank you"] = "thank ye kindly, matey",
      ["of course"] = "aye, of course", ["let's go"] = "weigh anchor, matey", ["come on"] = "come aboard, matey",
      ["wait"] = "hold fast", ["stop"] = "belay that", ["look"] = "spy with yer eye", ["listen"] = "hear me out, matey",
      ["good"] = "fair wind", ["bad"] = "foul", ["happy"] = "jolly as grog", ["sad"] = "downcast",
      ["angry"] = "sore as a barnacle", ["old"] = "weathered", ["young"] = "young pup",
      ["big"] = "great hulking", ["small"] = "wee", ["fast"] = "swift as the wind",
      ["slow"] = "slow as a tide", ["hard"] = "hard as oak", ["easy"] = "easy as calm seas",
      ["gold"] = "doubloons", ["price"] = "the asking price", ["deal"] = "a bargain", ["home"] = "the ship",
      ["house"] = "the cabin", ["food"] = "salt pork", ["bread"] = "hardtack", ["meat"] = "salt pork",
      ["ale"] = "grog", ["beer"] = "grog", ["brother"] = "shipmate", ["sister"] = "shipmate",
      ["mother"] = "me old mum", ["father"] = "the old man", ["family"] = "me crew", ["king"] = "the king o' thieves",
      ["queen"] = "the queen o' thieves", ["warrior"] = "swordsman", ["enemy"] = "the scurvy dog",
      ["sword"] = "me cutlass", ["axe"] = "me axe", ["shield"] = "me buckler", ["blood"] = "gore",
      ["life"] = "this salty life", ["living"] = "breathin'", ["dead"] = "in Davy Jones' locker",
      ["today"] = "this day", ["tomorrow"] = "the morrow", ["now"] = "this instant", ["later"] = "later, matey",
      ["here"] = "here aboard", ["there"] = "yonder", ["quick"] = "smartly now", ["wow"] = "blimey",
      ["cool"] = "fine as fair weather", ["awesome"] = "bully", ["terrible"] = "a dreadful sight",
      ["wonderful"] = "a treasure of a day", ["strange"] = "queer as a three-sided coin",
      ["don't"] = "don'", ["isn't"] = "ain't", ["aren't"] = "ain't", ["you're"] = "ye be", ["we're"] = "we be",
      ["they're"] = "they be", ["i don't know"] = "I dunno, matey", ["let me know"] = "tell me, matey",
      ["by the way"] = "by the way, matey", ["never mind"] = "never mind it, matey",
      ["well done"] = "well done, matey", ["good luck"] = "good luck, matey",
      ["see you later"] = "see ye later, matey",
    },
    patterns = { ["over"] = "o'er", ["around"] = "a'round" },
    sounds = { { "ing", "in'" }, { "our", "oor" }, { "and", "an'" }, { "er", "ar" } },
  },
  human = { key = "DIALECT_human",
    words = {
      ["hello"] = "well met", ["hi"] = "well met, good day", ["friend"] = "good sir", ["friends"] = "good folk",
      ["yes"] = "indeed", ["no"] = "certainly not", ["please"] = "if you please", ["thank"] = "I thank you",
      ["thanks"] = "my thanks", ["thank you"] = "I thank you kindly", ["good morning"] = "good morrow",
      ["goodbye"] = "fare thee well", ["of course"] = "of course", ["let's go"] = "let us be off",
      ["come on"] = "come along", ["wait"] = "a moment, if you please", ["stop"] = "hold there",
      ["look"] = "mark you", ["listen"] = "hear me out", ["good"] = "good", ["bad"] = "ill fortune",
      ["happy"] = "glad", ["sad"] = "downcast", ["angry"] = "wrathful", ["old"] = "venerable",
      ["young"] = "young", ["big"] = "great", ["small"] = "small", ["fast"] = "swift", ["slow"] = "measured",
      ["hard"] = "hard", ["easy"] = "easy", ["gold"] = "gold", ["price"] = "the price", ["home"] = "home",
      ["house"] = "dwelling", ["food"] = "fare", ["bread"] = "bread", ["meat"] = "meat", ["ale"] = "ale",
      ["beer"] = "ale", ["brother"] = "brother", ["sister"] = "sister", ["mother"] = "mother", ["father"] = "father",
      ["king"] = "the king", ["queen"] = "the queen", ["warrior"] = "soldier", ["enemy"] = "foe",
      ["sword"] = "sword", ["shield"] = "shield", ["today"] = "this day", ["tomorrow"] = "the morrow",
      ["now"] = "now", ["later"] = "in due course", ["here"] = "here", ["there"] = "there",
      ["sir"] = "good sir", ["madam"] = "good madam", ["lord"] = "my lord", ["lady"] = "my lady",
      ["don't"] = "do not", ["can't"] = "cannot", ["won't"] = "will not", ["isn't"] = "is not",
      ["aren't"] = "are not", ["wasn't"] = "was not", ["couldn't"] = "could not", ["wouldn't"] = "would not",
      ["didn't"] = "did not", ["doesn't"] = "does not", ["haven't"] = "have not", ["i'm"] = "I am",
      ["you're"] = "you are", ["we're"] = "we are", ["they're"] = "they are", ["let's"] = "let us",
      ["i don't know"] = "I do not know, friend", ["let me know"] = "tell me, friend",
      ["by the way"] = "by the way, friend", ["never mind"] = "never mind it, friend",
      ["well done"] = "well done, friend", ["good luck"] = "good luck to you, friend",
      ["see you later"] = "until we meet again, friend",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" } },
  },
  nightelf = { key = "DIALECT_nightelf",
    words = {
      ["hello"] = "greetings, traveler", ["hi"] = "well met, traveler", ["friend"] = "traveler",
      ["friends"] = "travelers", ["yes"] = "indeed", ["no"] = "nay", ["please"] = "if you would",
      ["thank"] = "my thanks to you", ["thanks"] = "my thanks", ["thank you"] = "Elune watch over you",
      ["good morning"] = "Elune's blessings this morning", ["goodbye"] = "Elune guide thy path",
      ["of course"] = "of course, traveler", ["let's go"] = "let us walk", ["come on"] = "come, traveler",
      ["wait"] = "a moment, traveler", ["stop"] = "stay thy step", ["look"] = "observe",
      ["listen"] = "listen well, traveler", ["good"] = "good", ["bad"] = "ill-omened", ["happy"] = "glad of heart",
      ["sad"] = "sorrowful", ["angry"] = "wroth", ["old"] = "elder", ["young"] = "young one",
      ["big"] = "great", ["small"] = "small", ["fast"] = "swift as starlight", ["slow"] = "slow as the turning of ages",
      ["hard"] = "hard", ["easy"] = "easy", ["gold"] = "gold", ["price"] = "the price", ["home"] = "the grove",
      ["house"] = "the hollow", ["food"] = "forest fare", ["bread"] = "bread", ["meat"] = "venison",
      ["ale"] = "moonberry wine", ["beer"] = "moonberry wine", ["brother"] = "brother", ["sister"] = "sister",
      ["mother"] = "mother", ["father"] = "father", ["king"] = "high priest", ["queen"] = "high priestess",
      ["warrior"] = "sentinel", ["enemy"] = "the profane one", ["sword"] = "blade", ["shield"] = "ward",
      ["today"] = "this night", ["tomorrow"] = "the coming night", ["now"] = "now", ["later"] = "in time",
      ["here"] = "here among the trees", ["there"] = "yonder, where Elune watches",
      ["moon"] = "Elune", ["star"] = "Elune's star", ["forest"] = "the forest", ["night"] = "Elune's hour",
      ["don't"] = "do not", ["can't"] = "cannot", ["won't"] = "will not", ["isn't"] = "is not",
      ["aren't"] = "are not", ["wasn't"] = "was not", ["couldn't"] = "could not", ["wouldn't"] = "would not",
      ["didn't"] = "did not", ["doesn't"] = "does not", ["haven't"] = "have not", ["i'm"] = "I am",
      ["you're"] = "thou art", ["we're"] = "we are", ["they're"] = "they are", ["let's"] = "let us",
      ["i don't know"] = "I do not know, traveler", ["let me know"] = "tell me, traveler",
      ["by the way"] = "by the way, traveler", ["never mind"] = "never mind it, traveler",
      ["well done"] = "well done, traveler", ["good luck"] = "Elune watch over thee, traveler",
      ["see you later"] = "until we meet again, traveler",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er", ["over"] = "o'er" },
    sounds = { { "ing", "in'" }, { "and", "an'" } },
  },
  bloodelf = { key = "DIALECT_bloodelf",
    words = {
      ["hello"] = "greetings", ["hi"] = "well met, darling", ["friend"] = "darling", ["friends"] = "dear ones",
      ["yes"] = "naturally", ["no"] = "certainly not", ["please"] = "if you insist, darling",
      ["thank"] = "my thanks, darling", ["thanks"] = "how kind", ["thank you"] = "you are a dear",
      ["good morning"] = "a beautiful morning, darling", ["goodbye"] = "do try to stay beautiful",
      ["of course"] = "of course, darling", ["let's go"] = "come along, darling", ["come on"] = "come, darling",
      ["wait"] = "do wait, darling", ["stop"] = "do stop that", ["look"] = "do look at that",
      ["listen"] = "listen carefully, darling", ["good"] = "exquisite", ["bad"] = "tacky", ["happy"] = "delighted",
      ["sad"] = "a tragedy", ["angry"] = "furious, darling", ["old"] = "antique", ["young"] = "fresh-faced",
      ["big"] = "grand", ["small"] = "petite", ["fast"] = "swift and graceful", ["slow"] = "painfully slow",
      ["hard"] = "hardly", ["easy"] = "effortless", ["gold"] = "gold, darling", ["price"] = "the price, darling",
      ["home"] = "Silvermoon, naturally", ["house"] = "the estate", ["food"] = "delicacies",
      ["bread"] = "fine bread", ["meat"] = "venison, darling", ["ale"] = "fine wine", ["beer"] = "fine wine",
      ["brother"] = "darling", ["sister"] = "darling", ["mother"] = "mother dear", ["father"] = "father dear",
      ["king"] = "the king", ["queen"] = "the queen", ["warrior"] = "a soldier, darling",
      ["enemy"] = "the vulgar foe", ["sword"] = "the elegant blade", ["shield"] = "the ward",
      ["today"] = "this lovely day", ["tomorrow"] = "tomorrow, darling", ["now"] = "immediately, darling",
      ["later"] = "later, darling", ["here"] = "here, darling", ["there"] = "over there, darling",
      ["beautiful"] = "ravishing", ["wonderful"] = "marvelous, darling", ["magic"] = "the finest magic",
      ["i don't know"] = "I don't know, darling", ["let me know"] = "tell me, darling",
      ["by the way"] = "by the way, darling", ["never mind"] = "never mind it, darling",
      ["well done"] = "well done, darling", ["good luck"] = "good luck, darling",
      ["see you later"] = "until later, darling",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" }, { "er", "a" } },
  },
  draenei = { key = "DIALECT_draenei",
    words = {
      ["hello"] = "the Light guide you", ["hi"] = "blessings upon you", ["friend"] = "friend",
      ["friends"] = "friends", ["yes"] = "indeed", ["no"] = "no, friend", ["please"] = "if you would",
      ["thank"] = "the Naaru bless you", ["thanks"] = "bless you", ["thank you"] = "the Light reward your kindness",
      ["good morning"] = "the Light's morning to you", ["goodbye"] = "walk in the Light",
      ["of course"] = "of course, friend", ["let's go"] = "let us walk in the Light", ["come on"] = "come, friend",
      ["wait"] = "a moment, friend", ["stop"] = "stay thy hand", ["look"] = "behold the Light",
      ["listen"] = "hear me, friend", ["good"] = "blessed", ["bad"] = "darkened", ["happy"] = "glad of heart",
      ["sad"] = "sorrowful", ["angry"] = "troubled", ["old"] = "elder", ["young"] = "young one",
      ["big"] = "great", ["small"] = "small", ["fast"] = "swift", ["slow"] = "patient",
      ["hard"] = "hard", ["easy"] = "easy", ["gold"] = "gold", ["price"] = "the price", ["home"] = "home",
      ["house"] = "dwelling", ["food"] = "nourishment", ["bread"] = "bread", ["meat"] = "meat",
      ["ale"] = "ale", ["beer"] = "ale", ["brother"] = "brother", ["sister"] = "sister",
      ["mother"] = "mother", ["father"] = "father", ["king"] = "prophet", ["queen"] = "prophetess",
      ["warrior"] = "vindicator", ["enemy"] = "the darkened one", ["sword"] = "blade of the Light",
      ["shield"] = "the Light's ward", ["today"] = "this day", ["tomorrow"] = "the morrow",
      ["now"] = "now", ["later"] = "in time", ["here"] = "here", ["there"] = "there",
      ["light"] = "the Light", ["dark"] = "the shadow", ["beautiful"] = "radiant", ["wonderful"] = "marvelous",
      ["don't"] = "do not", ["can't"] = "cannot", ["won't"] = "will not", ["isn't"] = "is not",
      ["aren't"] = "are not", ["wasn't"] = "was not", ["couldn't"] = "could not", ["wouldn't"] = "would not",
      ["didn't"] = "did not", ["doesn't"] = "does not", ["haven't"] = "have not", ["i'm"] = "I am",
      ["you're"] = "you are", ["we're"] = "we are", ["they're"] = "they are", ["let's"] = "let us",
      ["i don't know"] = "I do not know, friend", ["let me know"] = "tell me, friend",
      ["by the way"] = "by the way, friend", ["never mind"] = "never mind it, friend",
      ["well done"] = "well done, friend", ["good luck"] = "the Light guide you, friend",
      ["see you later"] = "until we meet again, friend",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" } },
  },
  tauren = { key = "DIALECT_tauren",
    words = {
      ["hello"] = "well met, friend", ["hi"] = "earthmother's blessings, friend", ["friend"] = "friend",
      ["friends"] = "friends", ["yes"] = "indeed, friend", ["no"] = "no, friend", ["please"] = "if you would, friend",
      ["thank"] = "thou hast my thanks", ["thanks"] = "my thanks to thee", ["thank you"] = "may the Earthmother watch thee",
      ["good morning"] = "the sun rises on thee, friend", ["goodbye"] = "walk with the Earthmother",
      ["of course"] = "of course, friend", ["let's go"] = "let us walk the plains", ["come on"] = "come, friend",
      ["wait"] = "a moment, friend", ["stop"] = "stay thy hoof", ["look"] = "see with the heart, friend",
      ["listen"] = "lend me thine ear, friend", ["good"] = "good", ["bad"] = "ill harvest",
      ["happy"] = "content", ["sad"] = "heavy of heart", ["angry"] = "slow to anger, quick to sorrow",
      ["old"] = "elder", ["young"] = "young calf", ["big"] = "great", ["small"] = "small",
      ["fast"] = "swift as the wind over the plains", ["slow"] = "slow as stone", ["hard"] = "hard as stone",
      ["easy"] = "gentle", ["gold"] = "gold", ["price"] = "the price", ["home"] = "the plains",
      ["house"] = "the lodge", ["food"] = "hearty fare", ["bread"] = "plains bread", ["meat"] = "roast kodo",
      ["ale"] = "strong ale", ["beer"] = "strong ale", ["brother"] = "brother", ["sister"] = "sister",
      ["mother"] = "mother", ["father"] = "father", ["king"] = "great chieftain", ["queen"] = "great mother",
      ["warrior"] = "brave", ["enemy"] = "foe", ["sword"] = "the totem-pole", ["shield"] = "the great shield",
      ["today"] = "this day", ["tomorrow"] = "the morrow", ["now"] = "now", ["later"] = "in season",
      ["here"] = "here on the plains", ["there"] = "over the ridge", ["earth"] = "the Earthmother",
      ["sky"] = "the sky father", ["sun"] = "the sun father", ["moon"] = "the moon",
      ["don't"] = "do not", ["can't"] = "cannot", ["won't"] = "will not", ["isn't"] = "is not",
      ["aren't"] = "are not", ["wasn't"] = "was not", ["couldn't"] = "could not", ["wouldn't"] = "would not",
      ["didn't"] = "did not", ["doesn't"] = "does not", ["haven't"] = "have not", ["i'm"] = "I am",
      ["you're"] = "thou art", ["we're"] = "we are", ["they're"] = "they are", ["let's"] = "let us",
      ["i don't know"] = "I do not know, friend", ["let me know"] = "tell me, friend",
      ["by the way"] = "by the way, friend", ["never mind"] = "never mind it, friend",
      ["well done"] = "well done, friend", ["good luck"] = "may the Earthmother watch thee, friend",
      ["see you later"] = "until we meet again, friend",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er", ["over"] = "o'er" },
    sounds = { { "ing", "in'" }, { "and", "an'" } },
  },
  pandaren = { key = "DIALECT_pandaren",
    words = {
      ["hello"] = "well met, traveler", ["hi"] = "greetings and good fortune", ["friend"] = "friend",
      ["friends"] = "friends", ["yes"] = "indeed", ["no"] = "not quite", ["please"] = "if you would",
      ["thank"] = "you have my thanks", ["thanks"] = "my thanks to you", ["thank you"] = "may fortune smile on you",
      ["good morning"] = "a fortunate morning to you", ["goodbye"] = "walk in fortune's favor",
      ["of course"] = "of course, friend", ["let's go"] = "let us journey", ["come on"] = "come, friend",
      ["wait"] = "one moment, friend", ["stop"] = "hold, friend", ["look"] = "see here",
      ["listen"] = "hear me out, friend", ["good"] = "good fortune", ["bad"] = "ill fortune",
      ["happy"] = "content", ["sad"] = "heavy-hearted", ["angry"] = "angered", ["old"] = "elder",
      ["young"] = "young one", ["big"] = "great", ["small"] = "small", ["fast"] = "swift",
      ["slow"] = "unhurried", ["hard"] = "challenging", ["easy"] = "easygoing",
      ["gold"] = "gold", ["price"] = "the price", ["home"] = "home valley", ["house"] = "dwelling",
      ["food"] = "a fine meal", ["bread"] = "steamed bread", ["meat"] = "savory meat",
      ["ale"] = "fine tea-ale", ["beer"] = "fine ale", ["tea"] = "fine tea", ["brother"] = "brother",
      ["sister"] = "sister", ["mother"] = "mother", ["father"] = "father", ["king"] = "emperor",
      ["queen"] = "empress", ["warrior"] = "monk", ["enemy"] = "foe", ["sword"] = "blade",
      ["shield"] = "ward", ["today"] = "this day", ["tomorrow"] = "tomorrow", ["now"] = "now",
      ["later"] = "in time", ["here"] = "here", ["there"] = "there", ["balance"] = "balance",
      ["fortune"] = "fortune", ["harmony"] = "harmony", ["peace"] = "peace",
      ["i don't know"] = "I do not know, friend", ["let me know"] = "tell me, friend",
      ["by the way"] = "by the way, friend", ["never mind"] = "never mind it, friend",
      ["well done"] = "well done, friend", ["good luck"] = "may fortune smile on you, friend",
      ["see you later"] = "may your burdens be light, friend",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" }, { "and", "an'" } },
  },
  nightborne = { key = "DIALECT_nightborne",
    words = {
      ["hello"] = "greetings, mortal", ["hi"] = "well met, mortal", ["friend"] = "mortal",
      ["friends"] = "mortals", ["yes"] = "naturally", ["no"] = "absurd", ["please"] = "if it pleases you, mortal",
      ["thank"] = "my thanks, mortal", ["thanks"] = "how generous of you",
      ["thank you"] = "the Nightwell provides, and so do you",
      ["good morning"] = "the night yields its pleasures to you", ["goodbye"] = "do try not to embarrass us",
      ["of course"] = "of course, mortal", ["let's go"] = "come along, mortal", ["come on"] = "come, mortal",
      ["wait"] = "do wait, mortal", ["stop"] = "do stop that, mortal", ["look"] = "do observe",
      ["listen"] = "attend me, mortal", ["good"] = "exquisite", ["bad"] = "vulgar", ["happy"] = "pleased",
      ["sad"] = "a disappointment", ["angry"] = "incensed", ["old"] = "ancient", ["young"] = "callow",
      ["big"] = "grand", ["small"] = "petty", ["fast"] = "swift", ["slow"] = "agonizingly slow",
      ["hard"] = "difficult", ["easy"] = "effortless", ["gold"] = "gold, mortal", ["price"] = "the price, mortal",
      ["home"] = "Suramar, naturally", ["house"] = "the estate", ["food"] = "delicacies",
      ["bread"] = "fine bread", ["meat"] = "venison", ["ale"] = "arcwine", ["beer"] = "arcwine",
      ["brother"] = "dear", ["sister"] = "dear", ["mother"] = "mother dear", ["father"] = "father dear",
      ["king"] = "the First Arcanist", ["queen"] = "the queen", ["warrior"] = "a soldier, mortal",
      ["enemy"] = "the uncouth foe", ["sword"] = "the elegant blade", ["shield"] = "the ward",
      ["today"] = "this evening", ["tomorrow"] = "tomorrow night", ["now"] = "immediately, mortal",
      ["later"] = "later, mortal", ["here"] = "here in Suramar", ["there"] = "over there, mortal",
      ["magic"] = "arcane majesty", ["beautiful"] = "ravishing", ["wonderful"] = "marvelous",
      ["i don't know"] = "I do not know, mortal", ["let me know"] = "tell me, mortal",
      ["by the way"] = "by the way, mortal", ["never mind"] = "never mind it, mortal",
      ["well done"] = "well done, mortal", ["good luck"] = "the Nightwell provides, mortal",
      ["see you later"] = "until the next soiree, mortal",
      ["hey"] = "you there", ["yeah"] = "indeed", ["ok"] = "very well", ["okay"] = "very well",
      ["sorry"] = "do forgive me", ["drink"] = "a glass of arcwine", ["wine"] = "arcwine",
      ["hungry"] = "positively famished", ["tired"] = "utterly drained", ["money"] = "coin, mortal",
      ["city"] = "the city of Suramar", ["party"] = "soiree", ["dance"] = "waltz", ["clothes"] = "finery",
      ["dress"] = "gown", ["ugly"] = "gauche", ["stupid"] = "uncultured", ["idiot"] = "simpleton",
      ["boring"] = "tedious", ["fun"] = "diverting", ["weird"] = "peculiar", ["great"] = "sublime",
      ["awesome"] = "divine", ["cool"] = "refined", ["nice"] = "charming", ["mana"] = "sweet mana",
      ["elf"] = "Shal'dorei", ["elves"] = "the Shal'dorei", ["night elf"] = "our rustic cousin",
      ["night elves"] = "our rustic cousins", ["spell"] = "incantation", ["book"] = "tome",
      ["library"] = "the archive", ["garden"] = "the terrace",
      ["good night"] = "rest well in the Nightwell's glow", ["guys"] = "darlings", ["dude"] = "darling",
      ["cheap"] = "common", ["expensive"] = "suitably costly",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" }, { "er", "a" }, { "our", "oor" } },
  },
  voidelf = { key = "DIALECT_voidelf",
    words = {
      ["hello"] = "the void greets you", ["hi"] = "well met, if the whispers allow", ["friend"] = "friend",
      ["friends"] = "friends", ["yes"] = "the whispers agree", ["no"] = "the whispers disagree",
      ["please"] = "if you would", ["thank"] = "the void thanks you", ["thanks"] = "my gratitude, such as it remains",
      ["thank you"] = "may the shadows be kind to you",
      ["good morning"] = "a shadowed morning to you", ["goodbye"] = "walk in shadow",
      ["of course"] = "of course", ["let's go"] = "let us slip away", ["come on"] = "come, friend",
      ["wait"] = "a moment — the whispers pause", ["stop"] = "still thy hand", ["look"] = "see through the veil",
      ["listen"] = "hear the whispers with me", ["good"] = "bearable", ["bad"] = "consuming",
      ["happy"] = "quietly glad", ["sad"] = "hollow", ["angry"] = "crackling with void-light",
      ["old"] = "ancient", ["young"] = "newly touched", ["big"] = "great", ["small"] = "small",
      ["fast"] = "swift as shadow", ["slow"] = "slow as drowning", ["hard"] = "hard",
      ["easy"] = "easy", ["gold"] = "gold", ["price"] = "the price", ["home"] = "the rift",
      ["house"] = "the shadowed dwelling", ["food"] = "sustenance, such as it is",
      ["bread"] = "bread", ["meat"] = "meat", ["ale"] = "dark ale", ["beer"] = "dark ale",
      ["brother"] = "fellow exile", ["sister"] = "fellow exile", ["mother"] = "mother", ["father"] = "father",
      ["king"] = "the exiled king", ["queen"] = "the exiled queen", ["warrior"] = "void-touched warrior",
      ["enemy"] = "foe", ["sword"] = "the void-forged blade", ["shield"] = "the shadow ward",
      ["today"] = "this day of whispers", ["tomorrow"] = "the morrow, gods willing",
      ["now"] = "now", ["later"] = "in time", ["here"] = "here, where the veil thins",
      ["there"] = "there, in the dark between", ["void"] = "the void", ["shadow"] = "the shadow",
      ["whisper"] = "the whispers", ["dark"] = "comforting dark",
      ["i don't know"] = "I do not know, friend", ["let me know"] = "tell me, friend",
      ["by the way"] = "by the way, friend", ["never mind"] = "never mind it, friend",
      ["well done"] = "well done, friend", ["good luck"] = "may the shadows be kind, friend",
      ["see you later"] = "until the shadows meet again, friend",
      ["hey"] = "hush", ["yeah"] = "the whispers agree", ["ok"] = "it is done", ["okay"] = "it is done",
      ["sorry"] = "forgive the shadows", ["idea"] = "whisper", ["darkness"] = "the beautiful dark",
      ["scary"] = "unsettling", ["weird"] = "void-touched", ["crazy"] = "whisper-mad",
      ["sleep"] = "drift into the dark", ["dream"] = "a vision from the Void", ["quiet"] = "hushed",
      ["voice"] = "whisper", ["voices"] = "whispers", ["secret"] = "something the Void showed me",
      ["fear"] = "dread", ["afraid"] = "unsettled", ["alone"] = "alone with the whispers",
      ["lost"] = "adrift in the Void", ["power"] = "shadow power", ["mage"] = "voidcaller",
      ["priest"] = "shadow-binder", ["blood elf"] = "sin'dorei", ["blood elves"] = "the sin'dorei",
      ["elf"] = "Ren'dorei", ["elves"] = "the Ren'dorei", ["great"] = "exquisite",
      ["nice"] = "pleasant enough", ["cool"] = "cold as the Rift", ["tired"] = "drained by the whispers",
      ["hungry"] = "hollow", ["talk"] = "whisper", ["strange"] = "void-strange",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" }, { "er", "a" } },
  },
  gilnean = { key = "DIALECT_gilnean",
    words = {
      ["hello"] = "wotcher", ["hi"] = "evenin', mate", ["friend"] = "mate", ["friends"] = "mates",
      ["yes"] = "aye, mate", ["no"] = "nah, mate", ["please"] = "if yer please", ["thank"] = "much obliged, mate",
      ["thanks"] = "ta, mate", ["thank you"] = "much obliged, mate",
      ["good morning"] = "mornin', mate", ["goodbye"] = "so long, mate",
      ["of course"] = "of course, mate", ["let's go"] = "let's be off, mate", ["come on"] = "come on, mate",
      ["wait"] = "hold on a tick, mate", ["stop"] = "hold there, mate", ["look"] = "look here, mate",
      ["listen"] = "listen up, mate", ["good"] = "proper good", ["bad"] = "proper rubbish",
      ["happy"] = "right pleased", ["sad"] = "down in the dumps, mate", ["angry"] = "fit to burst",
      ["old"] = "old as the hills", ["young"] = "young'un", ["big"] = "great big",
      ["small"] = "wee", ["fast"] = "quick as a blink", ["slow"] = "slow as treacle",
      ["hard"] = "bloody hard", ["easy"] = "easy as anythin'", ["gold"] = "coin", ["price"] = "the price, mate",
      ["home"] = "home turf", ["house"] = "me gaff", ["food"] = "grub", ["bread"] = "bread",
      ["meat"] = "roast", ["ale"] = "ale", ["beer"] = "ale", ["brother"] = "brother", ["sister"] = "sister",
      ["mother"] = "me ma", ["father"] = "me da", ["family"] = "kin", ["king"] = "the king, bless 'im",
      ["queen"] = "the queen, bless 'er", ["warrior"] = "fighter", ["enemy"] = "the other lot",
      ["sword"] = "me blade", ["shield"] = "me shield", ["today"] = "today, mate",
      ["tomorrow"] = "the morrow", ["now"] = "right now", ["later"] = "later, mate",
      ["here"] = "right here", ["there"] = "over there",
      ["i don't know"] = "I dunno, mate", ["let me know"] = "tell me, mate",
      ["by the way"] = "by the way, mate", ["never mind"] = "never mind it, mate",
      ["well done"] = "well done, mate", ["good luck"] = "good luck, mate",
      ["see you later"] = "see ya later, mate",
      ["hey"] = "I say", ["yeah"] = "quite", ["ok"] = "right-o", ["okay"] = "right-o",
      ["sorry"] = "beg pardon", ["very"] = "frightfully", ["really"] = "truly", ["great"] = "splendid",
      ["awesome"] = "smashing", ["cool"] = "capital", ["nice"] = "lovely", ["crazy"] = "barmy",
      ["stupid"] = "daft", ["idiot"] = "buffoon", ["tired"] = "knackered", ["hungry"] = "peckish",
      ["drink"] = "a spot of tea", ["tea"] = "a proper cuppa", ["coffee"] = "tea, surely",
      ["rain"] = "the Gilnean drizzle", ["fog"] = "proper Gilnean fog", ["wall"] = "the Greymane Wall",
      ["wolf"] = "worgen", ["werewolf"] = "worgen", ["trash"] = "rubbish", ["garbage"] = "rubbish",
      ["mom"] = "mum", ["guy"] = "chap", ["guys"] = "chaps", ["dinner"] = "supper", ["pants"] = "trousers",
      ["cookie"] = "biscuit", ["cookies"] = "biscuits", ["gun"] = "blunderbuss", ["rifle"] = "blunderbuss",
      ["hat"] = "top hat", ["curse"] = "the affliction",
    },
    patterns = { ["and"] = "an'", ["ing "] = "in' ", ["ever"] = "e'er" },
    sounds = { { "ing", "in'" }, { "and", "an'" }, { "th", "t" }, { "er", "a" } },
  },
  mechagnome = { key = "DIALECT_mechagnome",
    words = {
      ["hello"] = "unit greeting: hello", ["hi"] = "greeting protocol engaged", ["friend"] = "unit",
      ["friends"] = "units", ["yes"] = "affirmative", ["no"] = "negative", ["please"] = "requesting politely",
      ["thank"] = "gratitude subroutine running", ["thanks"] = "acknowledged with thanks",
      ["thank you"] = "gratitude acknowledged, unit",
      ["good morning"] = "morning diagnostic: optimal", ["goodbye"] = "unit departing. goodbye",
      ["of course"] = "affirmative, of course", ["let's go"] = "movement protocol engaged",
      ["come on"] = "proceed, unit", ["wait"] = "standby, unit", ["stop"] = "halt all processes",
      ["look"] = "optical sensors engaged", ["listen"] = "audio receptors open",
      ["good"] = "optimal", ["bad"] = "malfunctioning", ["happy"] = "morale subroutine positive",
      ["sad"] = "morale subroutine low", ["angry"] = "anger subroutine overheating",
      ["old"] = "legacy model", ["young"] = "latest model", ["big"] = "oversized unit",
      ["small"] = "compact unit", ["fast"] = "velocity maximal", ["slow"] = "velocity minimal",
      ["hard"] = "reinforced", ["easy"] = "no resistance detected", ["gold"] = "currency units",
      ["price"] = "the quoted price", ["home"] = "home base", ["house"] = "habitat module",
      ["food"] = "fuel intake", ["bread"] = "bread unit", ["meat"] = "protein unit",
      ["ale"] = "lubricant ale", ["beer"] = "lubricant ale", ["brother"] = "fellow unit",
      ["sister"] = "fellow unit", ["mother"] = "primary builder", ["father"] = "primary builder",
      ["family"] = "unit cluster", ["king"] = "high king unit", ["queen"] = "high queen unit",
      ["warrior"] = "combat unit", ["enemy"] = "hostile unit", ["sword"] = "blade module",
      ["shield"] = "defense module", ["today"] = "current cycle", ["tomorrow"] = "next cycle",
      ["now"] = "immediately", ["later"] = "at a later cycle", ["here"] = "current location",
      ["there"] = "target location", ["beep"] = "beep", ["click"] = "click-whirr",
      ["don't"] = "do not", ["can't"] = "cannot", ["won't"] = "will not", ["isn't"] = "is not",
      ["aren't"] = "are not", ["wasn't"] = "was not", ["couldn't"] = "could not", ["wouldn't"] = "would not",
      ["didn't"] = "did not", ["doesn't"] = "does not", ["haven't"] = "have not",
      ["i don't know"] = "database has no such entry", ["let me know"] = "transmit the data",
      ["by the way"] = "additional transmission", ["never mind"] = "disregard that packet",
      ["well done"] = "performance rated optimal", ["good luck"] = "success probability maximized",
      ["see you later"] = "reunion scheduled. until then",
      ["hey"] = "greetings, unit", ["yeah"] = "affirmative", ["ok"] = "acknowledged",
      ["okay"] = "acknowledged", ["sorry"] = "error logged", ["think"] = "compute",
      ["thinking"] = "computing", ["remember"] = "retrieve from memory banks",
      ["forget"] = "purge from memory", ["tired"] = "low on charge", ["sleep"] = "enter standby mode",
      ["hungry"] = "low on oil", ["eat"] = "refuel", ["drink"] = "lubricate", ["heart"] = "core processor",
      ["brain"] = "cognitive module", ["hand"] = "manipulator", ["hands"] = "manipulators",
      ["leg"] = "locomotion unit", ["legs"] = "locomotion units", ["body"] = "chassis",
      ["sick"] = "malfunctioning", ["broken"] = "non-functional", ["fix"] = "repair", ["dead"] = "offline",
      ["die"] = "go offline", ["love"] = "hold in high regard", ["feel"] = "detect", ["idea"] = "schematic",
      ["plan"] = "schematic", ["flesh"] = "frail organics", ["great"] = "optimal", ["nice"] = "satisfactory",
      ["cool"] = "efficient", ["weird"] = "anomalous", ["problem"] = "malfunction",
    },
    patterns = { ["ing "] = "in' " },
    sounds = { { "ing", "in'" }, { "and", "an'" }, { "th", "t" } },
  },
  kultiran = { key = "DIALECT_kultiran",
    words = {
      ["hello"] = "by the tides, well met", ["hi"] = "aye, well met", ["friend"] = "shipmate",
      ["friends"] = "shipmates", ["yes"] = "aye", ["no"] = "nay", ["please"] = "if ye please",
      ["thank"] = "much obliged", ["thanks"] = "my thanks to ye", ["thank you"] = "ye have my thanks, shipmate",
      ["good morning"] = "fair tides this morning", ["goodbye"] = "fair winds",
      ["of course"] = "aye, of course", ["let's go"] = "let's weigh anchor", ["come on"] = "come aboard",
      ["wait"] = "hold fast a moment", ["stop"] = "belay there", ["look"] = "spy yonder",
      ["listen"] = "hear me out, shipmate", ["good"] = "good as fair weather", ["bad"] = "foul as a storm",
      ["happy"] = "jolly as a full sail", ["sad"] = "downcast as a becalmed ship",
      ["angry"] = "sore as a barnacled hull", ["old"] = "weathered as driftwood", ["young"] = "a young pup",
      ["big"] = "great hulking", ["small"] = "wee little thing", ["fast"] = "swift as the tide race",
      ["slow"] = "slow as a tide turning", ["hard"] = "hard as oak keel", ["easy"] = "easy as a following sea",
      ["gold"] = "gold coin", ["price"] = "the price", ["home"] = "home port", ["house"] = "the dockside house",
      ["food"] = "salt fare", ["bread"] = "hardtack", ["meat"] = "salt pork", ["ale"] = "strong ale",
      ["beer"] = "strong ale", ["brother"] = "shipmate", ["sister"] = "shipmate", ["mother"] = "me mum",
      ["father"] = "the old man", ["family"] = "me crew", ["king"] = "the Lord Admiral",
      ["queen"] = "the queen", ["warrior"] = "ship's-warrior", ["enemy"] = "the scurvy foe",
      ["sword"] = "me cutlass", ["axe"] = "me boarding axe", ["shield"] = "me buckler",
      ["sea"] = "the sea", ["tide"] = "the tide", ["storm"] = "the storm", ["ship"] = "the good ship",
      ["today"] = "this day", ["tomorrow"] = "the morrow", ["now"] = "this instant", ["later"] = "later, shipmate",
      ["here"] = "here aboard", ["there"] = "yonder across the water",
      ["i don't know"] = "I dunno, shipmate", ["let me know"] = "tell me, shipmate",
      ["by the way"] = "by the way, shipmate", ["never mind"] = "never mind it, shipmate",
      ["well done"] = "well done, shipmate", ["good luck"] = "may the tides favor ye, shipmate",
      ["see you later"] = "till the next tide, shipmate",
      ["hey"] = "ahoy", ["yeah"] = "aye", ["ok"] = "aye aye", ["okay"] = "aye aye",
      ["sorry"] = "my apologies, mate", ["boat"] = "vessel", ["ocean"] = "the Great Sea",
      ["rain"] = "a squall", ["kitchen"] = "galley", ["floor"] = "deck", ["bed"] = "bunk", ["map"] = "chart",
      ["drink"] = "a mug of grog", ["rum"] = "good Kul Tiran rum", ["fish"] = "the catch",
      ["money"] = "doubloons", ["coins"] = "doubloons", ["great"] = "shipshape", ["nice"] = "fair",
      ["crazy"] = "mad as a gull", ["lazy"] = "a bilge rat", ["coward"] = "landlubber",
      ["stranger"] = "landlubber", ["captain"] = "cap'n", ["admiral"] = "the Lord Admiral",
      ["witch"] = "Drust hag", ["witches"] = "Drust hags", ["tired"] = "dead on me feet",
      ["hungry"] = "empty as a sunk barrel", ["bathroom"] = "the head", ["toilet"] = "the head",
    },
    patterns = { ["over"] = "o'er", ["around"] = "a'round" },
    sounds = { { "ing", "in'" }, { "our", "oor" }, { "er", "ar" }, { "and", "an'" } },
  },
  zandalari = { key = "DIALECT_zandalari",
    words = {
      ["hello"] = "bow low, mon", ["hi"] = "the King greets you, mon", ["friend"] = "mon",
      ["friends"] = "mons", ["yes"] = "it be so, mon", ["no"] = "it be not so, mon",
      ["please"] = "if it pleases de loa, mon", ["thank"] = "de loa bless you, mon",
      ["thanks"] = "t'anks to de loa, mon", ["thank you"] = "de loa smile upon you, mon",
      ["good morning"] = "de sun rises upon Zandalar, mon", ["goodbye"] = "walk wit' de loa",
      ["of course"] = "of course, mon", ["let's go"] = "we ride for de King, mon", ["come on"] = "come, mon",
      ["wait"] = "hold, mon", ["stop"] = "halt, mon", ["look"] = "behold, mon",
      ["listen"] = "hear de word, mon", ["good"] = "blessed by de loa", ["bad"] = "cursed by de loa",
      ["happy"] = "pleased as a king", ["sad"] = "heavy wit' grief", ["angry"] = "hot wit' rage",
      ["old"] = "elder of elders", ["young"] = "young blood", ["big"] = "great as a dino", ["small"] = "small mon",
      ["fast"] = "swift as de wind", ["slow"] = "slow as dry season", ["hard"] = "hard as stone", ["easy"] = "easy, mon",
      ["gold"] = "gold of Zandalar", ["price"] = "de price, mon", ["home"] = "Zandalar, mon",
      ["house"] = "de great hall", ["food"] = "royal feast", ["bread"] = "bread of de kings",
      ["meat"] = "feast-meat", ["ale"] = "royal ale", ["beer"] = "royal ale", ["brother"] = "bruddah",
      ["sister"] = "sistah", ["mother"] = "mudda", ["father"] = "fadda", ["family"] = "de royal kin",
      ["king"] = "de King", ["queen"] = "de Queen", ["warrior"] = "king's warrior", ["enemy"] = "de foe of Zandalar",
      ["sword"] = "de royal blade", ["shield"] = "de king's shield", ["loa"] = "de loa", ["god"] = "de loa",
      ["today"] = "dis day", ["tomorrow"] = "de morrow", ["now"] = "right now, mon", ["later"] = "later, mon",
      ["here"] = "here in Zandalar", ["there"] = "over dere, mon",
      ["i don't know"] = "me no know, mon", ["let me know"] = "tell me, mon", ["by the way"] = "by da way, mon",
      ["never mind"] = "neva mind, mon", ["well done"] = "well done, mon",
      ["good luck"] = "de loa smile upon you, mon", ["see you later"] = "until next time, mon",
      ["hey"] = "hail, mon", ["yeah"] = "ya, mon", ["ok"] = "it be good, mon", ["okay"] = "it be good, mon",
      ["sorry"] = "forgive me, mon", ["think"] = "t'ink", ["thing"] = "t'ing", ["things"] = "t'ings",
      ["nothing"] = "nuttin'", ["something"] = "somet'in'", ["everything"] = "everyt'ing",
      ["dinosaur"] = "devilsaur", ["dino"] = "raptor", ["pyramid"] = "de Great Seal",
      ["temple"] = "de temple of de loa", ["priest"] = "loa-speaker", ["prophet"] = "de prophet",
      ["blood"] = "de blood of kings", ["money"] = "de king's gold", ["magic"] = "voodoo", ["spell"] = "hex",
      ["great"] = "mighty", ["nice"] = "fine, mon", ["cool"] = "irie", ["crazy"] = "loa-touched",
      ["stupid"] = "foolish, mon", ["tired"] = "wearied", ["hungry"] = "ready for de feast",
      ["drink"] = "royal ale", ["throne"] = "de Golden Throne", ["boat"] = "de royal fleet",
    },
    patterns = { ["ing "] = "in' ", ["and"] = "an'" },
    sounds = { { "th", "d" }, { "ing", "in'" }, { "er", "a" }, { "ou", "u" } },
  },
  maghar = { key = "DIALECT_maghar",
    words = {
      ["hello"] = "lok'tar", ["hi"] = "greetings, warrior", ["friend"] = "brother", ["friends"] = "brothers",
      ["yes"] = "yes", ["no"] = "no", ["please"] = "please", ["thank"] = "you have my thanks", ["thanks"] = "my thanks",
      ["thank you"] = "the ancestors reward you",
      ["good morning"] = "the ancestors greet this morning", ["goodbye"] = "walk in the ancestors' steps",
      ["of course"] = "of course, brother", ["let's go"] = "to war, brother", ["come on"] = "come, brother",
      ["wait"] = "stand fast", ["stop"] = "halt", ["look"] = "eyes up", ["listen"] = "hear your brother",
      ["good"] = "good", ["bad"] = "weak", ["happy"] = "glad", ["sad"] = "sorrowful", ["angry"] = "furious",
      ["old"] = "old warrior", ["young"] = "young blood", ["big"] = "mighty", ["small"] = "small one",
      ["fast"] = "swift", ["slow"] = "slow", ["hard"] = "hard", ["easy"] = "easy",
      ["gold"] = "gold", ["price"] = "the price", ["home"] = "the homeland", ["house"] = "the den",
      ["food"] = "food", ["bread"] = "bread", ["meat"] = "meat", ["ale"] = "grog", ["beer"] = "ale",
      ["brother"] = "brother", ["sister"] = "sister", ["mother"] = "mother", ["father"] = "father",
      ["family"] = "blood", ["king"] = "overlord", ["queen"] = "overlord", ["warrior"] = "warrior",
      ["enemy"] = "foe", ["enemies"] = "foes", ["sword"] = "blade", ["axe"] = "axe", ["shield"] = "shield",
      ["blood"] = "blood", ["glory"] = "glory", ["honor"] = "honor", ["victory"] = "victory",
      ["ancestors"] = "the ancestors", ["today"] = "this day", ["tomorrow"] = "the next dawn",
      ["now"] = "now", ["later"] = "later", ["here"] = "here", ["there"] = "there",
      ["i don't know"] = "I do not know, brother", ["let me know"] = "tell me, brother",
      ["by the way"] = "by the way, brother", ["never mind"] = "never mind it, brother",
      ["well done"] = "well done, brother", ["good luck"] = "the ancestors watch over you, brother",
      ["see you later"] = "until we meet again, brother",
      ["hey"] = "lok'tar", ["yeah"] = "it is so", ["ok"] = "it is done", ["okay"] = "it is done",
      ["sorry"] = "I bear the shame", ["clan"] = "the Mag'har", ["spirit"] = "the ancestors",
      ["spirits"] = "the ancestors", ["elements"] = "the furies", ["wolf"] = "frostwolf", ["kill"] = "slay",
      ["fight"] = "battle", ["great"] = "mighty", ["nice"] = "strong", ["cool"] = "worthy",
      ["weak"] = "a weakling", ["coward"] = "an honorless dog", ["orc"] = "Mag'har", ["orcs"] = "the Mag'har",
      ["demon"] = "the Legion's filth", ["demons"] = "Legion filth", ["fel"] = "the cursed blood",
      ["drink"] = "grog", ["tired"] = "worn from battle", ["hungry"] = "hungry for meat",
      ["chief"] = "the warchief",
    },
    patterns = { ["and"] = "an'", ["ing "] = "in' " },
    sounds = { { "th", "da" }, { "ing", "in'" }, { "and", "an'" } },
  },
  highmountain = { key = "DIALECT_highmountain",
    words = {
      ["hello"] = "well met under the mountain sky", ["hi"] = "greetings from the peaks", ["friend"] = "friend",
      ["friends"] = "friends", ["yes"] = "indeed, friend", ["no"] = "no, friend", ["please"] = "if you would, friend",
      ["thank"] = "thou hast my thanks", ["thanks"] = "my thanks to thee",
      ["thank you"] = "may the mountain sky watch over thee",
      ["good morning"] = "the peaks greet thee this morning", ["goodbye"] = "walk under mountain skies",
      ["of course"] = "of course, friend", ["let's go"] = "let us climb together", ["come on"] = "come, friend",
      ["wait"] = "a moment, friend", ["stop"] = "stay thy step", ["look"] = "behold the peaks",
      ["listen"] = "lend me thine ear, friend", ["good"] = "good", ["bad"] = "ill weather",
      ["happy"] = "content", ["sad"] = "heavy of heart", ["angry"] = "slow to anger", ["old"] = "elder of the peaks",
      ["young"] = "young climber", ["big"] = "great as the mountain", ["small"] = "small",
      ["fast"] = "swift as a mountain stream", ["slow"] = "slow as stonefall", ["hard"] = "hard as granite",
      ["easy"] = "gentle", ["gold"] = "gold", ["price"] = "the price", ["home"] = "the high mountain",
      ["house"] = "the lodge", ["food"] = "mountain fare", ["bread"] = "hearth bread", ["meat"] = "roast goat",
      ["ale"] = "strong ale", ["beer"] = "strong ale", ["brother"] = "brother", ["sister"] = "sister",
      ["mother"] = "mother", ["father"] = "father", ["family"] = "kin of the peaks", ["king"] = "high chieftain",
      ["queen"] = "high mother", ["warrior"] = "brave of the peaks", ["enemy"] = "foe",
      ["sword"] = "blade", ["shield"] = "the great shield", ["mountain"] = "the mountain", ["sky"] = "the mountain sky",
      ["today"] = "this day", ["tomorrow"] = "the morrow", ["now"] = "now", ["later"] = "in season",
      ["here"] = "here under the peaks", ["there"] = "over the ridge",
      ["i don't know"] = "I do not know, friend", ["let me know"] = "tell me, friend",
      ["by the way"] = "by the way, friend", ["never mind"] = "never mind it, friend",
      ["well done"] = "well done, friend", ["good luck"] = "may the mountain sky watch over thee, friend",
      ["see you later"] = "until the peaks see us again, friend",
      ["hey"] = "greetings, traveler", ["yeah"] = "it is so", ["ok"] = "it is well", ["okay"] = "it is well",
      ["sorry"] = "I beg the mountain's pardon", ["mountains"] = "the high peaks",
      ["eagle"] = "the eagle spirit", ["spirit"] = "the spirits", ["spirits"] = "the ancestors",
      ["great"] = "mighty as the peak", ["nice"] = "good, friend", ["tired"] = "weary from the climb",
      ["hungry"] = "ready for the hunt", ["drink"] = "spring water", ["tribe"] = "the tribe",
      ["totem"] = "totem pole", ["tauren"] = "kin of Highmountain", ["rock"] = "mountain stone",
      ["river"] = "the mountain river", ["travel"] = "journey", ["path"] = "the trail",
      ["climb"] = "climb the cliffs",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er", ["over"] = "o'er" },
    sounds = { { "ing", "in'" }, { "and", "an'" } },
  },
  -- Tauren who moo: cow puns, herd talk and stretched "moo" sounds, plus a "Moo." now and then (see
  -- interject). Words that start with "mo" are drawn out ("more" -> "mooore"), and so is any "oo".
  moo = { key = "DIALECT_moo",
    words = {
      -- Greetings and farewells
      ["hello"] = "moo-llo", ["hi"] = "moo, hi", ["hey"] = "hey, moo", ["greetings"] = "moo-ny greetings",
      ["good morning"] = "a fine sunrise to you", ["good evening"] = "a fine moonrise to you",
      ["good night"] = "rest well in the tall grass", ["goodnight"] = "rest well in the tall grass",
      ["goodbye"] = "moo-bye", ["bye"] = "moo-bye", ["farewell"] = "graze well", ["cya"] = "moo-bye",
      ["see you later"] = "see you at the watering hole", ["see ya"] = "see you at the watering hole",
      ["welcome"] = "moo-st welcome",
      ["welcome back"] = "welcome back to the herd", ["wb"] = "welcome back to the herd",
      ["how are you"] = "how's the grazing", ["how are you doing"] = "how's the grazing",
      ["how's it going"] = "how's the grazing", ["what's up"] = "what's mooing", ["sup"] = "what's mooing",
      -- Yes, no and politeness
      ["yes"] = "moo, yes", ["yeah"] = "moo-yeah", ["yep"] = "yep, moo", ["no"] = "nooo", ["nope"] = "moo-pe",
      ["ok"] = "moo-kay", ["okay"] = "moo-kay", ["maybe"] = "moo-be", ["please"] = "pleeease",
      ["thank you"] = "thank moo", ["thanks"] = "moo-ch thanks", ["thank you so much"] = "thank moo so moo-ch",
      ["you're welcome"] = "you are moo-st welcome", ["sorry"] = "so sorry, moo", ["excuse me"] = "pardon my horns",
      ["no problem"] = "moo problem", ["no worries"] = "moo worries", ["of course"] = "of moo-rse",
      ["me too"] = "moo too", ["i don't know"] = "moo idea", ["no idea"] = "moo idea",
      ["never mind"] = "let it go to pasture", ["no way"] = "moo way", ["cheers"] = "horns up",
      -- Praise and feelings
      ["amazing"] = "a-moo-zing", ["amazed"] = "a-moo-zed", ["amazingly"] = "a-moo-zingly",
      ["marvelous"] = "moo-velous", ["marvellous"] = "moo-velous", ["wonderful"] = "wonder-moo",
      ["excellent"] = "udderly excellent", ["awesome"] = "udderly awesome", ["fantastic"] = "udderly fantastic",
      ["perfect"] = "udderly perfect", ["terrible"] = "udderly terrible", ["awful"] = "udderly awful",
      ["horrible"] = "udderly horrible", ["utterly"] = "udderly", ["totally"] = "udderly",
      ["absolutely"] = "udderly", ["completely"] = "udderly", ["very"] = "udderly", ["legendary"] = "legen-dairy",
      ["great"] = "grand", ["good job"] = "moo-velous work", ["well done"] = "well done, calf",

      ["beautiful"] = "lovely as a spring calf", ["cute"] = "cute as a calf", ["ugly"] = "ugly as a mud wallow",
      ["happy"] = "content as a cow", ["happy birthday"] = "happy calving day", ["glad"] = "glad as a calf in clover", ["sad"] = "low",
      ["lonely"] = "far from the herd", ["alone"] = "far from the herd",
      ["angry"] = "ready to stampede", ["mad"] = "fit to stampede", ["furious"] = "snorting mad",
      ["scared"] = "skittish", ["afraid"] = "skittish", ["nervous"] = "skittish", ["calm"] = "calm as a cud-chewer",
      ["tired"] = "ready to lie down in the grass", ["sleepy"] = "ready to lie down in the grass",
      ["bored"] = "bored as a grazing cow", ["boring"] = "dull as chewed cud", ["funny"] = "a-moo-sing",
      ["amusing"] = "a-moo-sing", ["amused"] = "a-moo-sed", ["hilarious"] = "a-moo-sing", ["weird"] = "odd as a two-headed calf",
      ["strange"] = "odd as a two-headed calf", ["crazy"] = "mad as a stampede", ["stupid"] = "moo-ronic",
      ["dumb"] = "dumb as a fence post", ["idiot"] = "moo-ron", ["moron"] = "moo-ron", ["fool"] = "moo-ron",
      ["silly"] = "daft as a calf", ["smart"] = "sharp as a horn tip", ["clever"] = "sharp as a horn tip",
      ["lucky"] = "clover-blessed", ["seriously"] = "moo-riously", ["serious"] = "moo-rious",
      ["humorous"] = "hu-moo-rous",
      -- Talk and thought
      ["think"] = "ruminate", ["thinking"] = "ruminating", ["wonder"] = "ruminate",
      ["message"] = "moo-ssage", ["messages"] = "moo-ssages", ["news"] = "moos", ["chat"] = "moo-chat",
      ["remember"] = "re-moo-mber", ["community"] = "com-moo-nity",
      ["hmm"] = "hmmooo", ["hmmm"] = "hmmooo", ["mmm"] = "mmmooo", ["moo"] = "moooo", ["oops"] = "moops",
      ["whoops"] = "moops", ["haha"] = "moo-ha-ha", ["hahaha"] = "moo-ha-ha", ["lol"] = "moo-ha-ha",
      ["lmao"] = "moo-ha-ha", ["rofl"] = "rolling in the grass", ["omg"] = "holy cow", ["oh my"] = "holy cow",
      ["oh my god"] = "holy cow", ["what the hell"] = "what in the Earthmother's name",
      ["wtf"] = "what in the Earthmother's name", ["hell yeah"] = "moo, yeah",
      -- Chat shorthand, the herd's way
      ["brb"] = "back after a quick graze", ["afk"] = "off grazing", ["gtg"] = "must mooove",
      ["g2g"] = "must mooove", ["omw"] = "trotting over", ["idk"] = "moo idea", ["np"] = "moo problem",
      ["ty"] = "thank moo", ["thx"] = "moo-ch thanks", ["gg"] = "well grazed, herd", ["gl"] = "may the herd run with you",
      ["good luck"] = "may the herd run with you", ["lfg"] = "looking for a herd", ["grats"] = "con-graz-ulations",
      ["gratz"] = "con-graz-ulations", ["gz"] = "con-graz-ulations", ["congrats"] = "con-graz-ulations",
      ["congratulations"] = "con-graz-ulations",
      -- The herd: people and kin
      ["friend"] = "herdmate", ["friends"] = "herdmates", ["buddy"] = "herdmate", ["pal"] = "herdmate",
      ["guys"] = "herd", ["y'all"] = "herd", ["folks"] = "herdfolk", ["people"] = "herdfolk",
      ["everyone"] = "every-moo-ne", ["everybody"] = "every-moo-dy", ["anyone"] = "any-moo-ne",
      ["someone"] = "some-moo-ne", ["nobody"] = "no-moo-dy", ["party"] = "herd", ["group"] = "herd",
      ["raid"] = "great herd", ["guild"] = "tribe", ["team"] = "herd", ["brother"] = "herd-brother",
      ["sister"] = "herd-sister", ["bro"] = "herd-brother", ["sis"] = "herd-sister", ["dude"] = "bull",
      ["dad"] = "the old bull", ["father"] = "the old bull", ["mom"] = "moo-ma", ["mum"] = "moo-ma",
      ["mama"] = "moo-ma", ["kid"] = "calf", ["kids"] = "calves", ["child"] = "calf", ["children"] = "calves",
      ["baby"] = "wee calf", ["boss"] = "lead bull", ["leader"] = "lead bull", ["chief"] = "chieftain",
      ["king"] = "great bull", ["queen"] = "herd mother", ["enemy"] = "predator", ["enemies"] = "predators",
      ["stranger"] = "stray", ["strangers"] = "strays", ["newbie"] = "new calf", ["noob"] = "new calf",
      -- Body and hooves
      ["foot"] = "hoof", ["feet"] = "hooves", ["hand"] = "hoof", ["hands"] = "hooves", ["boots"] = "hoof-wraps",
      ["shoes"] = "hoof-wraps", ["hair"] = "mane", ["nose"] = "snout", ["tummy"] = "four stomachs",
      ["stomach"] = "four stomachs", ["belly"] = "four stomachs",
      -- Moving about
      ["walk"] = "trot", ["walking"] = "trotting", ["walked"] = "trotted", ["run"] = "stampede",
      ["running"] = "stampeding", ["ran"] = "stampeded", ["charge"] = "stampede", ["jump"] = "buck",
      ["jumping"] = "bucking", ["dance"] = "hoof-dance", ["dancing"] = "hoof-dancing", ["hurry"] = "stampede along",
      ["let's go"] = "let's mooove", ["lets go"] = "let's mooove", ["come on"] = "come along, herd",
      ["wait"] = "hold your hooves", ["hold on"] = "hold your hooves", ["stop"] = "whoa there",
      ["watch out"] = "mind your hooves", ["look out"] = "mind your hooves", ["careful"] = "sure-hoofed",
      ["fight"] = "lock horns", ["fighting"] = "locking horns", ["argue"] = "lock horns", ["arguing"] = "locking horns",
      ["fast"] = "quick as a kodo",
      ["slow"] = "slow as a grazing kodo", ["sleep"] = "rest in the tall grass", ["sleeping"] = "resting in the tall grass",
      ["bed"] = "grass bed", ["die"] = "go to the great pasture", ["died"] = "went to the great pasture",
      ["dead"] = "gone to the great pasture",
      -- Size and strength
      ["big"] = "big as a kodo", ["huge"] = "kodo-sized", ["small"] = "calf-sized", ["tiny"] = "calf-sized",
      ["strong"] = "strong as a bull", ["weak"] = "wobbly as a newborn calf", ["hot"] = "hot as a summer pasture",
      ["cold"] = "cold as a winter pasture",
      -- Grazing
      ["eat"] = "graze", ["eating"] = "grazing", ["ate"] = "grazed", ["food"] = "good grazing",
      ["hungry"] = "ready to graze", ["snack"] = "cud", ["breakfast"] = "sunrise graze", ["lunch"] = "midday graze",
      ["dinner"] = "evening graze", ["meal"] = "good graze", ["delicious"] = "tasty as fresh clover",
      ["yummy"] = "tasty as fresh clover", ["tasty"] = "clover-sweet", ["grass"] = "sweet grass",
      ["salad"] = "a fine pile of greens", ["milk"] = "moo-juice", ["cheese"] = "aged moo-juice",
      ["beef"] = "*nervous moo*", ["steak"] = "*nervous moo*", ["burger"] = "*nervous moo*",
      ["hamburger"] = "*nervous moo*", ["water"] = "creek water", ["ale"] = "grass ale", ["beer"] = "grass ale",
      -- Coin and trade
      ["money"] = "moolah", ["cash"] = "moolah", ["price"] = "moolah",
      ["expensive"] = "a lot of moolah", ["cheap"] = "cheap as hay", ["rich"] = "full of moolah",
      ["vendor"] = "trader", ["shop"] = "trading post",
      -- Words with a moo inside
      ["moment"] = "moo-ment", ["mood"] = "moood", ["moon"] = "mooon", ["music"] = "moosic", ["museum"] = "mooseum",
      ["must"] = "moost", ["much"] = "moo-ch", ["magic"] = "moogic", ["mana"] = "moo-na", ["mulgore"] = "moolgore",
      ["remove"] = "re-mooove", ["smooth"] = "smoooth", ["immune"] = "im-moo-ne",
      -- Home and the Earthmother
      ["house"] = "longhouse", ["town"] = "camp", ["city"] = "great camp",
      ["field"] = "pasture", ["earth"] = "the Earthmother", ["nature"] = "the Earthmother's green",
      ["today"] = "this sunrise", ["tomorrow"] = "next sunrise", ["yesterday"] = "last sunrise",
      ["tonight"] = "under the moon", ["morning"] = "sunrise",
    },
    patterns = {},
    sounds = { { "oo", "ooo" } },
    starts = { { "mo", "mooo" } },
    interject = { chance = 40, sayings = { "moo", "mooo", "moooo", "moo moo" } },
  },
  lightforged = { key = "DIALECT_lightforged",
    words = {
      ["hello"] = "the Light's blessing upon you", ["hi"] = "walk in the Light, friend",
      ["friend"] = "brother", ["friends"] = "brothers", ["yes"] = "for the Light, yes", ["no"] = "the Light forbids it",
      ["please"] = "if the Light wills it", ["thank"] = "the Light reward you",
      ["thanks"] = "blessed be thy kindness", ["thank you"] = "may the Light's fire keep thee",
      ["good morning"] = "the Light rises on thee", ["goodbye"] = "burn bright, brother",
      ["of course"] = "for the Light, of course", ["let's go"] = "march for the Light",
      ["come on"] = "come, brother", ["wait"] = "stand fast in the Light", ["stop"] = "halt, in the Light's name",
      ["look"] = "behold the Light's fire", ["listen"] = "hear the Light's call",
      ["good"] = "blessed", ["bad"] = "darkened", ["happy"] = "alight with joy",
      ["sad"] = "dimmed", ["angry"] = "righteous fire", ["old"] = "long-forged", ["young"] = "newly lit",
      ["big"] = "great", ["small"] = "small", ["fast"] = "swift as holy fire", ["slow"] = "slow",
      ["hard"] = "unbreakable", ["easy"] = "easy", ["gold"] = "tribute gold", ["price"] = "the offering price",
      ["home"] = "the burning home", ["house"] = "the forge-dwelling", ["food"] = "sustenance",
      ["bread"] = "bread", ["meat"] = "meat", ["ale"] = "ale", ["beer"] = "ale",
      ["brother"] = "brother", ["sister"] = "sister", ["mother"] = "mother", ["father"] = "father",
      ["king"] = "the adjutant", ["queen"] = "the adjutant", ["warrior"] = "lightforged warrior",
      ["enemy"] = "fuel for the fire", ["sword"] = "blade of holy fire", ["shield"] = "the Light's bulwark",
      ["light"] = "the Light", ["fire"] = "holy fire", ["burn"] = "burn bright",
      ["today"] = "this burning day", ["tomorrow"] = "the morrow's dawn", ["now"] = "now, for the Light",
      ["later"] = "when the Light wills", ["here"] = "here in the fire", ["there"] = "there, where darkness gathers",
      ["i don't know"] = "I do not know, brother", ["let me know"] = "tell me, brother",
      ["by the way"] = "by the way, brother", ["never mind"] = "never mind it, brother",
      ["well done"] = "well done, brother", ["good luck"] = "the Light is with you, brother",
      ["see you later"] = "for the Light, brother",
      ["hey"] = "Light keep you", ["yeah"] = "by the Light, yes", ["ok"] = "so the Light wills",
      ["okay"] = "so the Light wills", ["sorry"] = "the Light forgive me", ["great"] = "radiant",
      ["nice"] = "blessed", ["cool"] = "sanctified", ["fight"] = "crusade", ["war"] = "the Eternal War",
      ["demon"] = "the Legion's spawn", ["demons"] = "Legion spawn", ["army"] = "the Army of the Light",
      ["ship"] = "the Vindicaar", ["prayer"] = "litany", ["pray"] = "seek the Light", ["hope"] = "faith",
      ["believe"] = "have faith", ["dark"] = "unlit", ["evil"] = "tainted",
      ["tired"] = "weary from the long war", ["hungry"] = "in need of sustenance",
      ["drink"] = "blessed water", ["soldier"] = "crusader", ["holy"] = "Light-blessed",
      ["heal"] = "mend in the Light",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" }, { "and", "an'" } },
  },
  dracthyr = { key = "DIALECT_dracthyr",
    words = {
      ["hello"] = "the Aspects watch over you", ["hi"] = "greetings, traveler",
      ["friend"] = "traveler", ["friends"] = "travelers", ["yes"] = "indeed", ["no"] = "not so",
      ["please"] = "if you would, traveler", ["thank"] = "you have my thanks", ["thanks"] = "my gratitude to you",
      ["thank you"] = "may the flights watch over you",
      ["good morning"] = "the dawn-flight greets you", ["goodbye"] = "soar safely",
      ["of course"] = "of course, traveler", ["let's go"] = "let us take flight", ["come on"] = "come, traveler",
      ["wait"] = "a moment, traveler", ["stop"] = "stay thy wing", ["look"] = "behold the skies",
      ["listen"] = "lend me thine ear, traveler", ["good"] = "good", ["bad"] = "ill-omened",
      ["happy"] = "glad of heart", ["sad"] = "sorrowful", ["angry"] = "wroth", ["old"] = "elder",
      ["young"] = "young fledgling", ["big"] = "great", ["small"] = "small", ["fast"] = "swift as the wind",
      ["slow"] = "slow", ["hard"] = "hard", ["easy"] = "easy", ["gold"] = "gold", ["price"] = "the price",
      ["home"] = "the Forbidden Reach", ["house"] = "the roost", ["food"] = "nourishment",
      ["bread"] = "bread", ["meat"] = "fresh meat", ["ale"] = "ale", ["beer"] = "ale",
      ["brother"] = "clutchmate", ["sister"] = "clutchmate", ["mother"] = "the great mother",
      ["father"] = "the great father", ["family"] = "the flight", ["king"] = "aspect",
      ["queen"] = "aspect", ["warrior"] = "dracthyr warrior", ["enemy"] = "foe",
      ["sword"] = "claw-blade", ["shield"] = "scale-ward", ["dragon"] = "dracthyr", ["flight"] = "flight",
      ["sky"] = "the skies", ["wing"] = "wing", ["today"] = "this day", ["tomorrow"] = "the morrow",
      ["now"] = "now", ["later"] = "in time", ["here"] = "here", ["there"] = "there",
      ["aspect"] = "Aspect",
      ["i don't know"] = "I do not know, traveler", ["let me know"] = "tell me, traveler",
      ["by the way"] = "by the way, traveler", ["never mind"] = "never mind it, traveler",
      ["well done"] = "well done, traveler", ["good luck"] = "may the flights watch over you, traveler",
      ["see you later"] = "until our wings cross again, traveler",
      ["hey"] = "hail", ["yeah"] = "it is so", ["ok"] = "acknowledged", ["okay"] = "acknowledged",
      ["sorry"] = "I regret it", ["fly"] = "take wing", ["flying"] = "on the wing", ["wings"] = "my wings",
      ["egg"] = "clutch egg", ["eggs"] = "the clutch", ["dragons"] = "the flights",
      ["sleep"] = "the long slumber", ["wake"] = "awaken", ["awake"] = "awakened", ["great"] = "mighty",
      ["nice"] = "agreeable", ["cool"] = "worthy", ["weird"] = "unknown to me",
      ["tired"] = "weary after slumber", ["hungry"] = "ravenous", ["remember"] = "recall from the old days",
      ["scales"] = "my scales", ["isles"] = "the Dragon Isles",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er", ["over"] = "o'er" },
    sounds = { { "ing", "in'" }, { "and", "an'" } },
  },
  skyborne = { key = "DIALECT_skyborne",
    -- The Skyborne of Zephras Isle: High Order scholars and Windshaper riders in one tongue,
    -- elegant and wind-shaped, with Darnassian grace under every sentence.
    words = {
      ["hello"] = "the winds greet you, traveler", ["hi"] = "well met upon the wind",
      ["friend"] = "traveler", ["friends"] = "travelers", ["yes"] = "the wind agrees", ["no"] = "the wind says otherwise",
      ["please"] = "if you would, traveler", ["thank"] = "you have my thanks", ["thanks"] = "my thanks ride with you",
      ["thank you"] = "may favorable winds carry you",
      ["good morning"] = "the dawn wind greets you", ["goodbye"] = "may the winds bear you safely",
      ["of course"] = "of course, traveler", ["let's go"] = "let us ride the wind", ["come on"] = "come, traveler",
      ["wait"] = "a moment, traveler", ["stop"] = "stay thy course", ["look"] = "see with the wind's eye",
      ["listen"] = "hear the wind with me", ["good"] = "fair", ["bad"] = "foul-wind",
      ["happy"] = "light as a tailwind", ["sad"] = "heavy as a headwind", ["angry"] = "storm-wroth",
      ["old"] = "elder of the winds", ["young"] = "young fledgling", ["big"] = "great",
      ["small"] = "small", ["fast"] = "swift as the Zephras current", ["slow"] = "slow as a dying breeze",
      ["hard"] = "hard", ["easy"] = "easy as gliding", ["gold"] = "gold", ["price"] = "the price, traveler",
      ["home"] = "Zephras Isle, ever drifting", ["house"] = "the roost", ["food"] = "sky-fare",
      ["bread"] = "bread", ["meat"] = "roasted meat", ["ale"] = "cloud-ale", ["beer"] = "cloud-ale",
      ["brother"] = "wingmate", ["sister"] = "wingmate", ["mother"] = "mother of the winds",
      ["father"] = "father of the winds", ["family"] = "the flight", ["king"] = "windspeaker king",
      ["queen"] = "windspeaker queen", ["warrior"] = "skyward warrior", ["enemy"] = "the grounded foe",
      ["sword"] = "wind-blade", ["shield"] = "the wind-ward", ["bow"] = "sky-bow",
      ["today"] = "this day's wind", ["tomorrow"] = "the morrow's drift", ["now"] = "now, on the wind",
      ["later"] = "when the wind turns", ["here"] = "here above the clouds", ["there"] = "yonder, where the wind goes",
      ["wind"] = "the wind", ["sky"] = "the open sky", ["cloud"] = "the cloud-sea", ["wing"] = "wing",
      ["wings"] = "wings", ["fly"] = "take wing", ["flying"] = "riding the wind", ["glide"] = "glide",
      ["fall"] = "fall, then catch the wind", ["storm"] = "the sky's temper", ["isle"] = "the isle",
      ["high order"] = "the High Order", ["windshaper"] = "Windshaper",
      ["beautiful"] = "fair as dawn over Zephras", ["wonderful"] = "marvelous as a tailwind",
      ["strange"] = "strange as the rift winds", ["dangerous"] = "perilous as a downdraft",
      ["quick"] = "swift with the current", ["slowly"] = "drift slowly",
      ["i don't know"] = "I do not know, traveler", ["let me know"] = "tell me, traveler",
      ["by the way"] = "by the way, traveler", ["never mind"] = "never mind it, traveler",
      ["well done"] = "well done, traveler", ["good luck"] = "may favorable winds carry you, traveler",
      ["see you later"] = "until the skies bring you back, traveler",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er", ["over"] = "o'er" },
    sounds = { { "ing", "in'" }, { "er", "a" }, { "our", "oor" } },
  },
  earthen = { key = "DIALECT_earthen",
    words = {
      ["hello"] = "stone and duty greet you", ["hi"] = "well met, living one", ["friend"] = "living one",
      ["friends"] = "living ones", ["yes"] = "affirmed", ["no"] = "denied", ["please"] = "requesting politely",
      ["thank"] = "gratitude recorded in stone", ["thanks"] = "thanks recorded",
      ["thank you"] = "may stone and soil keep you",
      ["good morning"] = "the dawn enters the mountain", ["goodbye"] = "return to stone safely",
      ["of course"] = "of course", ["let's go"] = "proceed with duty", ["come on"] = "proceed, living one",
      ["wait"] = "stand by", ["stop"] = "halt", ["look"] = "observe",
      ["listen"] = "hear this, living one", ["good"] = "sound", ["bad"] = "cracked",
      ["happy"] = "settled content", ["sad"] = "weathered by sorrow", ["angry"] = "stone-hearted rage",
      ["old"] = "ancient stone", ["young"] = "newly shaped", ["big"] = "great stone",
      ["small"] = "small stone", ["fast"] = "swift", ["slow"] = "slow as stone settling",
      ["hard"] = "hard as granite", ["easy"] = "easy", ["gold"] = "gold vein", ["price"] = "the price in ore",
      ["home"] = "the mountain hall", ["house"] = "stone dwelling", ["food"] = "fuel for the living",
      ["bread"] = "bread", ["meat"] = "meat, for the living", ["ale"] = "ale", ["beer"] = "ale",
      ["brother"] = "fellow earthen", ["sister"] = "fellow earthen", ["mother"] = "the Maker",
      ["father"] = "the Maker", ["family"] = "the shaped kin", ["king"] = "stone king",
      ["queen"] = "stone queen", ["warrior"] = "stone warrior", ["enemy"] = "the fracture",
      ["sword"] = "stone blade", ["shield"] = "stone shield", ["stone"] = "stone", ["earth"] = "the earth",
      ["today"] = "this cycle", ["tomorrow"] = "the next cycle", ["now"] = "now",
      ["later"] = "in a later cycle", ["here"] = "here in the stone", ["there"] = "there, where the stone thins",
      ["don't"] = "do not", ["can't"] = "cannot", ["won't"] = "will not", ["isn't"] = "is not",
      ["aren't"] = "are not", ["wasn't"] = "was not", ["couldn't"] = "could not", ["wouldn't"] = "would not",
      ["didn't"] = "did not", ["doesn't"] = "does not", ["haven't"] = "have not", ["i'm"] = "I am",
      ["you're"] = "you are", ["we're"] = "we are", ["they're"] = "they are", ["let's"] = "let us",
      ["hey"] = "greetings, living one", ["yeah"] = "affirmed", ["ok"] = "acknowledged",
      ["okay"] = "acknowledged", ["sorry"] = "error noted in stone", ["think"] = "process",
      ["remember"] = "recall from the stone", ["forget"] = "erode", ["tired"] = "weathered thin",
      ["hungry"] = "in need of fuel", ["drink"] = "fuel", ["heart"] = "core", ["body"] = "stone form",
      ["broken"] = "fractured", ["crack"] = "fracture", ["titan"] = "the Makers", ["titans"] = "the Makers",
      ["work"] = "duty", ["job"] = "duty", ["great"] = "well-forged", ["nice"] = "sound", ["cool"] = "steady",
      ["weird"] = "irregular", ["crazy"] = "unstable", ["dwarf"] = "flesh-born kin",
      ["dwarves"] = "flesh-born kin", ["machine"] = "titan device", ["cave"] = "deep hall",
    },
    patterns = { ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" }, { "and", "an'" } },
  },
  darkiron = { key = "DIALECT_darkiron",
    words = {
      ["hello"] = "the Shadowforge greets ye", ["hi"] = "aye, well met", ["friend"] = "lad", ["friends"] = "lads",
      ["yes"] = "aye", ["no"] = "nae", ["please"] = "if ye'd be so kind", ["thank"] = "much obliged",
      ["thanks"] = "ta", ["thank you"] = "the forge thanks ye", ["good morning"] = "mornin', the forges are hot",
      ["goodbye"] = "may yer forge stay hot", ["of course"] = "o' course", ["let's go"] = "let's be off",
      ["come on"] = "come on, lad", ["wait"] = "hold yer fire", ["stop"] = "cool it", ["look"] = "have a look",
      ["listen"] = "lend an ear", ["good"] = "good an' hot", ["bad"] = "slag", ["happy"] = "glowin'",
      ["sad"] = "cold as ash", ["angry"] = "fumin'", ["old"] = "old as the mountain", ["young"] = "wee",
      ["big"] = "mighty", ["small"] = "wee", ["fast"] = "quick as a spark", ["slow"] = "slow as coolin' slag",
      ["hard"] = "hard as black iron", ["easy"] = "easy as pourin' ore", ["gold"] = "dark gold",
      ["price"] = "the price in iron", ["home"] = "the Shadowforge", ["house"] = "me hold", ["food"] = "grub",
      ["bread"] = "black bread", ["meat"] = "seared meat", ["ale"] = "Dark Iron ale", ["beer"] = "Dark Iron ale",
      ["drink"] = "a pint o' Dark Iron", ["brother"] = "brother o' the forge", ["sister"] = "sister o' the forge",
      ["mother"] = "mum", ["father"] = "da", ["family"] = "the clan", ["king"] = "the emperor",
      ["queen"] = "Queen Moira", ["warrior"] = "ironclad", ["enemy"] = "the foe", ["sword"] = "black iron blade",
      ["shield"] = "black iron shield", ["hammer"] = "me hammer", ["forge"] = "the Black Forge",
      ["lava"] = "molten rock", ["hot"] = "forge-hot", ["cold"] = "cold as a dead forge",
      ["today"] = "this day", ["tomorrow"] = "the morrow", ["now"] = "right now", ["later"] = "later on",
      ["here"] = "here in the Shadowforge", ["there"] = "over yonder", ["you"] = "ye", ["your"] = "yer",
      ["my"] = "me", ["don't"] = "dinnae", ["can't"] = "cannae", ["won't"] = "willnae",
      ["great"] = "grand", ["nice"] = "braw", ["cool"] = "well tempered", ["tired"] = "burnt out",
      ["hungry"] = "starvin'", ["i don't know"] = "I dinnae ken", ["let me know"] = "let me ken",
      ["by the way"] = "by the by", ["never mind"] = "ne'er mind", ["well done"] = "well forged",
      ["good luck"] = "may yer anvil ring true", ["see you later"] = "see ye at the forge",
    },
    patterns = { ["and"] = "an'", ["ever"] = "e'er", ["never"] = "ne'er" },
    sounds = { { "ing", "in'" }, { "our", "oor" } },
  },
  vulpera = { key = "DIALECT_vulpera",
    words = {
      ["hello"] = "hey there, friend", ["hi"] = "howdy, friend", ["friend"] = "pal", ["friends"] = "pals",
      ["yes"] = "yip", ["no"] = "nope, nope", ["please"] = "pretty please", ["thank"] = "thanks a bunch",
      ["thanks"] = "much obliged, pal", ["thank you"] = "you're a real pal",
      ["good morning"] = "sun's up, the caravan's moving", ["goodbye"] = "safe travels on the sands",
      ["of course"] = "sure thing", ["let's go"] = "the caravan moves out", ["come on"] = "c'mon",
      ["wait"] = "hold your tail", ["stop"] = "whoa there", ["look"] = "take a peek", ["listen"] = "ears up",
      ["good"] = "shiny", ["bad"] = "busted", ["happy"] = "tail-waggin' happy", ["sad"] = "droopy-eared",
      ["angry"] = "fur-bristlin' mad", ["old"] = "old as the dunes", ["young"] = "a little kit",
      ["big"] = "huge", ["small"] = "pocket-sized", ["fast"] = "quick as a fox",
      ["slow"] = "slow as a caravan in a sandstorm", ["hard"] = "tough", ["easy"] = "easy as nabbin' shinies",
      ["gold"] = "shinies", ["money"] = "shinies", ["treasure"] = "shinies", ["price"] = "the asking trade",
      ["home"] = "the caravan", ["house"] = "the wagon", ["food"] = "snacks", ["bread"] = "trail bread",
      ["meat"] = "jerky", ["ale"] = "cactus juice", ["beer"] = "cactus juice", ["drink"] = "cactus juice",
      ["water"] = "precious water", ["brother"] = "den-mate", ["sister"] = "den-mate", ["mother"] = "mama",
      ["father"] = "papa", ["family"] = "the caravan", ["king"] = "the big boss", ["queen"] = "the big boss",
      ["warrior"] = "scrapper", ["enemy"] = "the sethrak", ["sword"] = "sharp stick", ["shield"] = "pot lid",
      ["trade"] = "a deal", ["desert"] = "Vol'dun", ["now"] = "right now", ["later"] = "later, pal",
      ["here"] = "right here", ["there"] = "over yonder", ["great"] = "super shiny", ["nice"] = "neat",
      ["cool"] = "slick", ["tired"] = "dog-tired", ["hungry"] = "starvin'", ["junk"] = "perfectly good scrap",
      ["trash"] = "perfectly good scrap", ["i don't know"] = "beats me", ["let me know"] = "give a yip",
      ["by the way"] = "oh, and", ["never mind"] = "forget it, pal", ["well done"] = "nice work, pal",
      ["good luck"] = "may your tail stay bushy", ["see you later"] = "see ya down the trail",
    },
    patterns = {},
    sounds = { { "ing", "in'" } },
  },
}

-- A rule list the player builds in the dialect builder: { { from = "friend", to = "bruddah" }, ... }.
-- Rules are plain text, matched as plain substrings (never Lua patterns). A blank row is kept (it is
-- a row waiting to be typed into); the engine only applies rules with both sides set.
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

function Dialect.cleanRules(list, fromMax, toMax)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, rule in ipairs(list) do
    if type(rule) == "table" then
      local from = type(rule.from) == "string" and trim(rule.from) or ""
      local to = type(rule.to) == "string" and trim(rule.to) or ""
      if fromMax then from = ns.Schema.cut(from, fromMax) end
      if toMax then to = ns.Schema.cut(to, toMax) end
      out[#out + 1] = { from = from, to = to }
    end
  end
  return out
end

-- The old one-box custom dictionary ("word = replacement" per line or comma) parsed into the same
-- rule shape, so whatever a player already wrote appears as rows in the builder and still applies.
function Dialect.parseRules(text)
  local out = {}
  if type(text) ~= "string" then return out end
  for part in (text .. "\n"):gmatch("(.-)[\n,]") do
    local from, to = part:match("^%s*(.-)%s*=%s*(.-)%s*$")
    if from and from ~= "" and to ~= "" then out[#out + 1] = { from = from, to = to } end
  end
  return out
end

-- For words, a letter, digit or apostrophe on either side means a part of another word. For plain
-- substrings (the "patterns") any neighboring letter counts, but punctuation and spaces do not.
-- Text is UTF-8: an accented letter is a letter ("no" is not a word inside "noël"), while
-- typographic punctuation and symbols (… — “ ” « » ¡ ¿ and the like) are not, and a curly
-- apostrophe joins a word only between two letters ("I’m").
local RSQUO = "\226\128\153"   -- ’

-- The whole character ending just before position at (and where it starts), or starting at at (and
-- where it ends).
local function charBefore(text, at)
  if at <= 1 then return nil end
  local i = at - 1
  while i > 1 and text:byte(i) >= 128 and text:byte(i) < 192 do i = i - 1 end
  return text:sub(i, at - 1), i
end

local function charAt(text, at)
  if at > #text then return nil end
  local j = at
  if text:byte(at) >= 192 then
    while j < #text and text:byte(j + 1) >= 128 and text:byte(j + 1) < 192 do j = j + 1 end
  end
  return text:sub(at, j), j
end

local function isLetter(c)
  if not c then return false end
  local b1 = c:byte(1)
  if b1 < 128 then return c:find("^%w$") ~= nil end
  if b1 < 192 then return false end
  local cp
  if b1 < 224 then cp = (b1 % 32) * 64 + (c:byte(2) or 128) % 64
  elseif b1 < 240 then cp = (b1 % 16) * 4096 + ((c:byte(2) or 128) % 64) * 64 + (c:byte(3) or 128) % 64
  else return true end
  if cp <= 0xBF or cp == 0xD7 or cp == 0xF7 then return false end         -- Latin-1 punctuation and signs
  if cp >= 0x2000 and cp <= 0x2BFF then return false end                    -- punctuation, symbols, arrows
  if cp >= 0x3000 and cp <= 0x303F then return false end                    -- CJK punctuation
  if cp >= 0xFF01 and cp <= 0xFF0F then return false end                    -- full-width punctuation
  return true
end

-- Whether the character just before position at (wordCharBefore), or the one starting at at
-- (wordCharAt), belongs to the word next to it.
local function wordCharBefore(text, at)
  local c, i = charBefore(text, at)
  if not c then return false end
  if c == "'" or isLetter(c) then return true end
  return c == RSQUO and isLetter((charBefore(text, i))) and isLetter((charAt(text, at)))
end

local function wordCharAt(text, at)
  local c, j = charAt(text, at)
  if not c then return false end
  if c == "'" or isLetter(c) then return true end
  return c == RSQUO and isLetter((charAt(text, j + 1))) and isLetter((charBefore(text, at)))
end

local function wordBoundary(text, a, b)
  return not wordCharBefore(text, a) and not wordCharAt(text, b + 1)
end

local function patternBoundary(text, a, b)
  return not isLetter((charBefore(text, a))) and not isLetter((charAt(text, b + 1)))
end

-- What comes before the text being dialected, when it is the rest of a line typed so far (see
-- Dialect.apply's before): whether the text starts mid-sentence, and the word just before it.
local contextMid, contextTail = false, ""

-- Whether position at starts a sentence: nothing but spaces and opening quotes or brackets before
-- it, back to the start of the text (unless the text goes on a sentence begun before it) or to a
-- full stop, question or exclamation mark.
local function sentenceStart(text, at)
  local i = at - 1
  while i > 0 do
    local c = text:sub(i, i)
    if c:find("[%s\"'%(%[%*]") then
      i = i - 1
    elseif i >= 3 and (text:sub(i - 2, i) == "“" or text:sub(i - 2, i) == "‘") then
      i = i - 3
    else
      return c:find("[%.!%?]") ~= nil
    end
  end
  return not contextMid
end

-- Where the word holding position at begins.
local function wordStart(text, at)
  local i = at
  while i > 1 and wordCharBefore(text, i) do i = (select(2, charBefore(text, i))) end
  return i
end

local function capitalise(s) return s:sub(1, 1):upper() .. s:sub(2) end

-- Two or more letters, all capitals.
local function allCapitals(letters) return #letters >= 2 and letters:upper() == letters end

-- Give the replacement the casing of the source: shouted (two or more letters, all capitals) stays
-- shouted, a capitalized word stays capitalized. A lone "I" is a lowercase word that English always
-- capitalizes, so it only capitalizes its replacement at the start of a sentence. Shorthand (short)
-- written in capitals is an abbreviation (BRB, LOL), not shouting: its words are only capitalized.
local function likeCase(source, replacement, atStart, short)
  if source == "I" then return atStart and capitalise(replacement) or replacement end
  local letters = source:gsub("%A", "")
  if allCapitals(letters) and not short then return replacement:upper() end
  local first = source:sub(1, 1)
  if first:lower() ~= first then return capitalise(replacement) end
  return replacement
end

-- Letter sounds leave names alone: a capitalized word that does not start a sentence is a name
-- (Thrall stays Thrall), so no sound rule touches it. Dictionary words are matched as whole words
-- and are not held back this way.
local function soundAllowed(text, a)
  local start = wordStart(text, a)
  local first = text:sub(start, start)
  if not first:find("%u") then return true end
  return sentenceStart(text, start)
end

-- A replacement that opens with the very word just before it ("the village" in Troll: "da" then
-- "da village") drops its own copy of that word, so the line never says "da da village".
local WORD_RUN = "[%w'\128-\255]+"

local function unrepeated(before, value)
  local first = value:match("^(" .. WORD_RUN .. ")%s")
  if not first then return value end
  local previous = (contextTail .. before):match("(" .. WORD_RUN .. ")%s+$")
  if not previous or previous:lower() ~= first:lower() then return value end
  local rest = value:sub(#first + 1):gsub("^%s+", "")
  if rest == "" then return value end
  if first:sub(1, 1):lower() ~= first:sub(1, 1) and rest:sub(1, 1):upper() ~= rest:sub(1, 1) then
    rest = capitalise(rest)
  end
  return rest
end

-- A word-start sound (a dialect's starts) changes only the opening letters of a word at least four
-- letters long, and like any sound it leaves names alone: "more" becomes "mooore", but "mob",
-- "almost" and Moira do not change.
local START_MIN = 4

local function startAllowed(text, a)
  if wordCharBefore(text, a) or not soundAllowed(text, a) then return false end
  local letters, at = 0, a
  while letters < START_MIN do
    local c, j = charAt(text, at)
    if not isLetter(c) then return false end
    letters, at = letters + 1, j + 1
  end
  return true
end

-- strength (0..100, nil for full) makes each replacement a coin the dialect wins that often: at 50
-- a word is dialected about half the time, which is how the probabilistic accent addons feel.
local function strengthWins(strength)
  if not strength or strength >= 100 then return true end
  if strength <= 0 then return false end
  return ns.random(100) <= strength
end

local EMPTY_MATCHES = {}

-- Every place an entry matches text, case-blind, where allowed says it may and the strength roll is
-- won. All are found on the text as it was, so a replacement is never re-transformed by a later
-- entry ("thank you" -> "thou hast my thanks" keeps its "my").
local function collectMatches(text, entryList, allowed, isWord, strength, lower)
  if not entryList or #entryList == 0 then return EMPTY_MATCHES end
  lower = lower or text:lower()
  local matches = {}
  for _, entry in ipairs(entryList) do
    local word, replacement, short = entry[1], entry[2], entry[3]
    local pos = 1
    while true do
      local a, b = lower:find(word, pos, true)
      if not a then break end
      if allowed(text, a, b) and strengthWins(strength) then
        local source = text:sub(a, b)
        local atStart = source == "I" and sentenceStart(text, a)
        matches[#matches + 1] = { a = a, b = b, value = likeCase(source, replacement, atStart, short),
          word = isWord }
      end
      pos = b + 1
    end
  end
  return matches
end

local function byMatchSpan(one, other)
  if one.a ~= other.a then return one.a < other.a end
  return (one.b - one.a) > (other.b - other.a)
end

-- Put the matches' replacements into text. Where two start together the longer wins, and a match
-- that overlaps one already placed is dropped.
local function spliceMatches(text, matches)
  if #matches == 0 then return text end
  table.sort(matches, byMatchSpan)
  local out, pos = {}, 1
  for _, match in ipairs(matches) do
    if match.a >= pos then
      out[#out + 1] = text:sub(pos, match.a - 1)
      out[#out + 1] = (match.word and match.value:find("%s")) and unrepeated(table.concat(out), match.value) or match.value
      pos = match.b + 1
    end
  end
  out[#out + 1] = text:sub(pos)
  return table.concat(out)
end

local function overlapsAny(match, matches)
  for _, other in ipairs(matches) do
    if match.a <= other.b and other.a <= match.b then return true end
  end
  return false
end

local function append(list, items)
  for _, item in ipairs(items) do list[#list + 1] = item end
end

-- Replace whole words and phrases, then letter sounds in the gaps they leave (never inside a word
-- the dictionary already replaced), then patterns. Entry lists come longest first (see byLength).
local function rewrite(text, words, patterns, strength, sounds, starts)
  local lower = text:lower()
  local wordMatches = collectMatches(text, words, wordBoundary, true, strength, lower)
  local all = {}
  append(all, wordMatches)
  -- Where sounds overlap, the one that starts first wins, so a word-start sound beats a sound inside
  -- the same letters ("mooth" with starts mo = mooo and sound oo = ooo: "mooo" + "oth").
  local soundMatches = {}
  if starts and #starts > 0 then append(soundMatches, collectMatches(text, starts, startAllowed, false, strength, lower)) end
  if sounds and #sounds > 0 then append(soundMatches, collectMatches(text, sounds, soundAllowed, false, strength, lower)) end
  for _, match in ipairs(soundMatches) do
    if not overlapsAny(match, wordMatches) then all[#all + 1] = match end
  end
  local dialected = spliceMatches(text, all)
  if not patterns or #patterns == 0 then return dialected end
  return spliceMatches(dialected, collectMatches(dialected, patterns, patternBoundary, true, strength))
end

local function dictionary(name)
  return name and DIALECTS[name] or DIALECTS.none
end

function Dialect.list(customName)
  local order = { "none", "troll", "stranglethorn", "zandalari", "dwarf", "darkiron", "orc", "maghar", "human", "elf", "nightelf",
    "bloodelf", "nightborne", "voidelf", "skyborne", "draenei", "lightforged", "tauren", "highmountain", "moo", "forsaken",
    "gnome", "mechagnome", "gilnean", "goblin", "vulpera", "pandaren", "kultiran", "dracthyr", "earthen", "pirate" }
  local out = {}
  for i, name in ipairs(order) do
    out[i] = { name = name, label = ns.L(DIALECTS[name].key) }
  end
  if type(customName) == "string" and customName ~= "" then
    out[#out + 1] = { name = "custom", label = customName }
  end
  return out
end

-- The word and sound dictionaries of a built-in dialect as builder rules, for copying into a
-- custom one. Word-start sounds and sayings (the moo dialect's) have no builder row and stay with the
-- built-in: as plain sounds they would reach the middle of words. Patterns are folded into the
-- words, since both match only where no letter touches them ("and" but not the "and" in "candle");
-- a word rule for the same text wins.
function Dialect.rules(name)
  local dialect = dictionary(name)
  local words, sounds = {}, {}
  for word, to in pairs(dialect.words) do words[#words + 1] = { from = word, to = to } end
  for from, to in pairs(dialect.patterns) do
    local key = trim(from):lower()
    if key ~= "" and not dialect.words[key] then words[#words + 1] = { from = trim(from), to = trim(to) } end
  end
  for _, pair in ipairs(dialect.sounds or {}) do sounds[#sounds + 1] = { from = pair[1], to = pair[2] } end
  table.sort(words, function(a, b) return a.from < b.from end)
  table.sort(sounds, function(a, b) return a.from < b.from end)
  return words, sounds
end

function Dialect.known(name) return DIALECTS[name] ~= nil end

-- Spelling shorthand and slang understood in every dialect. Each short form is replaced by plain
-- English, or by the dialect's own word for that English when the dialect has one ("u" becomes "ya"
-- in Troll, because Troll says "you" as "ya"). Distinctive slang only: ordinary words that merely
-- have a slang sense (cap, bet, mid, slay, goat) are left alone so normal speech is never mangled,
-- and so is "y", which as often means yes as why. Only a chosen dialect reads shorthand: normal
-- speech leaves the player's typing exactly as it is.
local SHARED = {
  ["u"] = "you", ["ur"] = "your", ["r"] = "are", ["k"] = "okay",
  ["pls"] = "please", ["plz"] = "please", ["thx"] = "thanks", ["ty"] = "thank you",
  ["np"] = "no problem", ["yw"] = "you're welcome", ["idk"] = "I don't know",
  ["imo"] = "in my opinion", ["imho"] = "in my opinion", ["btw"] = "by the way",
  ["omw"] = "on my way", ["brb"] = "be right back", ["afk"] = "away from keyboard",
  ["tbh"] = "to be honest", ["ngl"] = "not going to lie", ["fr"] = "for real",
  ["irl"] = "in real life", ["rn"] = "right now", ["tho"] = "though", ["thru"] = "through",
  ["til"] = "until", ["b4"] = "before", ["gr8"] = "great", ["m8"] = "mate",
  ["any1"] = "anyone", ["every1"] = "everyone", ["some1"] = "someone", ["no1"] = "no one",
  ["lol"] = "ha", ["omg"] = "oh my", ["gg"] = "well played",
  ["rizz"] = "charm", ["rizzing"] = "charming", ["rizzler"] = "charmer",
  ["rizzing her up"] = "charming her", ["rizzing him up"] = "charming him",
  ["rizzing them up"] = "charming them",
  ["sus"] = "suspicious", ["sussy"] = "suspicious", ["bussin"] = "excellent",
  ["no cap"] = "honestly", ["lowkey"] = "quietly", ["highkey"] = "openly",
}

-- A rule may hold no control byte (the engine marks shielded links with those, see shield below)
-- and no "|": an escape code put into a line by a rule would make the game refuse the whole send.
local function usable(from, to)
  if from == "" or to == "" then return false end
  for _, s in ipairs({ from, to }) do
    if s:find("[\1-\31|]") or s:find("\0", 1, true) then return false end
  end
  return true
end

-- Longest first, and alphabetical among the same length, so the order never depends on pairs().
local function byLength(a, b)
  if #a[1] ~= #b[1] then return #a[1] > #b[1] end
  return a[1] < b[1]
end

-- Entries keyed by their lowercase source, so a later rule for the same word replaces an earlier one.
-- short marks a shorthand entry (see likeCase).
local function keyed()
  local map, order, shorts = {}, {}, {}
  return {
    set = function(from, to, short)
      if not map[from] then order[#order + 1] = from end
      map[from] = to
      shorts[from] = short or nil
    end,
    get = function(from) return map[from] end,
    list = function()
      local out = {}
      for _, from in ipairs(order) do out[#out + 1] = { from, map[from], shorts[from] } end
      table.sort(out, byLength)
      return out
    end,
  }
end

-- The words, patterns and sounds of a dialect, plus the player's own word and sound rules (the old
-- one-box dictionary is still read, so packs made before the builder keep their words). The
-- player's rules replace a built-in entry for the same word or sound. Builder rules belong to the
-- player's own dialect ("custom"): the caller passes them only when that dialect is chosen.
--
-- Building the lists is the costly part (a few hundred entries set, cleaned and sorted), and it is
-- asked for on every line, every layer and, with "Rewrite as I type", every word typed. So the last
-- lists built are kept and used again while the dialect, the old one-box text and the builder rules
-- read the same. The rules are compared by what they say, so an edit is used at once.
local cacheName, cacheCustom, cacheRules, cacheWords, cachePatterns, cacheSounds, cacheStarts

-- What a list of builder rules says, as one string: equal strings, equal rules. Only text rules count,
-- as only they are used (Dialect.cleanRules).
local function textOrEmpty(value) return type(value) == "string" and value or "" end

local function rulesKey(list)
  if type(list) ~= "table" or #list == 0 then return "" end
  local parts = {}
  for _, rule in ipairs(list) do
    if type(rule) == "table" then
      parts[#parts + 1] = textOrEmpty(rule.from) .. "\0" .. textOrEmpty(rule.to)
    else
      parts[#parts + 1] = ""
    end
  end
  return table.concat(parts, "\1")
end

local function dialectEntries(name, custom, extraWords, extraSounds)
  local rules = rulesKey(extraWords) .. "\2" .. rulesKey(extraSounds)
  if cacheWords and name == cacheName and custom == cacheCustom and rules == cacheRules then
    return cacheWords, cachePatterns, cacheSounds, cacheStarts
  end
  local dialect = dictionary(name)
  local words, patterns, sounds, starts = keyed(), keyed(), keyed(), keyed()
  for word, replacement in pairs(dialect.words) do words.set(word:lower(), replacement) end
  for from, to in pairs(dialect.patterns) do patterns.set(from:lower(), to) end
  for _, pair in ipairs(dialect.sounds or {}) do sounds.set(pair[1]:lower(), pair[2]) end
  for _, pair in ipairs(dialect.starts or {}) do starts.set(pair[1]:lower(), pair[2]) end
  for _, rule in ipairs(Dialect.parseRules(custom)) do
    if usable(rule.from, rule.to) then words.set(rule.from:lower(), rule.to) end
  end
  for _, rule in ipairs(Dialect.cleanRules(extraWords)) do
    if usable(rule.from, rule.to) then words.set(rule.from:lower(), rule.to) end
  end
  for _, rule in ipairs(Dialect.cleanRules(extraSounds)) do
    if usable(rule.from, rule.to) then sounds.set(rule.from:lower(), rule.to) end
  end
  -- Shorthand and slang go last, and only in a chosen dialect: the dialect and the player's own
  -- rules always win the same token, and the short form takes the dialect's (or the player's) own
  -- word for the plain one where there is such a word.
  if name ~= "none" and DIALECTS[name] then
    for short, plain in pairs(SHARED) do
      if not words.get(short) then words.set(short, words.get(plain:lower()) or plain, true) end
    end
  end
  local wordList, patternList, soundList, startList = words.list(), patterns.list(), sounds.list(), starts.list()
  cacheName, cacheCustom, cacheRules = name, custom, rules
  cacheWords, cachePatterns, cacheSounds, cacheStarts = wordList, patternList, soundList, startList
  return wordList, patternList, soundList, startList
end

-- Text a dialect must never touch is set aside before any pass and put back exactly as it was.
-- Chat links are parsed by the client from the code inside them: items, quests, spells,
-- achievements, professions, players and battle.net all use the same |H...|h form for their
-- clickable span, with |K for a battle.net link, |T for a texture, |A for an atlas, |W for a waypoint,
-- and color codes (|cffRRGGBB, the named |cnNAME:, and |r). Web addresses and raid markers
-- ({star}, {rt1}) are left as typed too. URLs go first, before anything inside them is set aside.
local SHIELDS = {
  "%a+://[^%s|]+", "[Ww][Ww][Ww]%.[^%s|]+", "{[^{}|]*}",
  "|H.-|h.-|h", "|W.-|w", "|K.-|k", "|T.-|t", "|A.-|a",
  "|cn[%w_]+:", "|c%x%x%x%x%x%x%x%x", "|r", "|n",
}

-- A shielded span is replaced by a token: byte 1, its number written in bytes 16-31, byte 2. No
-- rule can hold those bytes (see usable above), no word or letter pattern matches them, and they
-- are not spaces, so a token is never changed, split or matched as part of a word.
local TOKEN = "\1([\16-\31]+)\2"
local TOKEN_AT = "^" .. TOKEN
local TOKEN_UNCAPTURED = "\1[\16-\31]+\2"

local function token(n)
  local digits = ""
  repeat
    digits = string.char(16 + n % 16) .. digits
    n = math.floor(n / 16)
  until n == 0
  return "\1" .. digits .. "\2"
end

local function tokenIndex(digits)
  local n = 0
  for i = 1, #digits do n = n * 16 + (digits:byte(i) - 16) end
  return n
end

local function replaceRanges(text, kept, ranges)
  for i = #ranges, 1, -1 do
    local a, b = ranges[i][1], ranges[i][2]
    if a and b and a <= b then
      kept[#kept + 1] = text:sub(a, b)
      text = text:sub(1, a - 1) .. token(#kept) .. text:sub(b + 1)
    end
  end
  return text
end

-- Parentheses stay as typed, nested ones included. An unclosed "(" keeps the rest of the line.
local function protectParens(text, kept)
  local ranges, i = {}, 1
  while i <= #text do
    if text:sub(i, i) == "(" then
      local depth, j = 1, i + 1
      while j <= #text and depth > 0 do
        local c = text:sub(j, j)
        if c == "(" then depth = depth + 1
        elseif c == ")" then depth = depth - 1 end
        j = j + 1
      end
      if depth == 0 then
        ranges[#ranges + 1] = { i, j - 1 }
        i = j
      else
        ranges[#ranges + 1] = { i, #text }
        break
      end
    else
      i = i + 1
    end
  end
  return replaceRanges(text, kept, ranges)
end

-- A paired *asterisk* span stays as typed. One * with no partner keeps the rest of the line.
local function protectStars(text, kept)
  local ranges, i = {}, 1
  while i <= #text do
    local a = text:find("*", i, true)
    if not a then break end
    local b = text:find("*", a + 1, true)
    if not b then
      ranges[#ranges + 1] = { a, #text }
      break
    end
    ranges[#ranges + 1] = { a, b }
    i = b + 1
  end
  return replaceRanges(text, kept, ranges)
end

local function byLonger(a, b) return #a > #b end
local keepCacheKey, keepCacheList

local function sortedKeepWords(words)
  if type(words) ~= "table" or #words == 0 then return nil end
  local allStrings = true
  for i = 1, #words do
    if type(words[i]) ~= "string" then allStrings = false break end
  end
  local key = allStrings and table.concat(words, "\0") or nil
  if key and key == keepCacheKey then return keepCacheList end
  local list = {}
  for _, word in ipairs(words) do
    if type(word) == "string" and word ~= "" then list[#list + 1] = word:lower() end
  end
  if #list == 0 then return nil end
  table.sort(list, byLonger)
  if key then keepCacheKey, keepCacheList = key, list end
  return list
end

-- Whole words on the voice's keep list, longest first, never as part of a longer word.
local function protectWords(text, kept, words)
  local list = sortedKeepWords(words)
  if not list then return text end
  local lower, ranges, i = text:lower(), {}, 1
  while i <= #lower do
    local n
    if not wordCharBefore(text, i) then
      for _, word in ipairs(list) do
        local last = i + #word - 1
        if last <= #lower and lower:sub(i, last) == word and not wordCharAt(text, last + 1) then
          n = #word
          break
        end
      end
    end
    if n then
      ranges[#ranges + 1] = { i, i + n - 1 }
      i = i + n
    else
      i = i + 1
    end
  end
  return replaceRanges(text, kept, ranges)
end

local function shield(text, keep)
  local kept = {}
  local function keepSpan(span)
    kept[#kept + 1] = span
    return token(#kept)
  end
  if text:find("://", 1, true) then text = text:gsub(SHIELDS[1], keepSpan) end
  if text:find("[Ww][Ww][Ww]%.") then text = text:gsub(SHIELDS[2], keepSpan) end
  if text:find("{", 1, true) then text = text:gsub(SHIELDS[3], keepSpan) end
  if text:find("|", 1, true) then
    for i = 4, #SHIELDS do text = text:gsub(SHIELDS[i], keepSpan) end
  end
  if text:find("(", 1, true) then text = protectParens(text, kept) end
  if text:find("*", 1, true) then text = protectStars(text, kept) end
  text = protectWords(text, kept, keep)
  return text, kept
end

-- Put the spans back; a span set aside later may hold one set aside earlier, so this repeats until
-- no token is left.
local function restore(text, kept)
  if #kept == 0 then return text end
  for _ = 1, #SHIELDS + 4 do
    local found = false
    text = text:gsub(TOKEN, function(digits)
      found = true
      return kept[tokenIndex(digits)] or ""
    end)
    if not found then break end
  end
  return text
end

-- Cut a line to one chat message (255 bytes) without breaking anything in it: links, textures and
-- color codes stay whole or go whole, the cut falls between words where it can (else between
-- characters), and a color left open by the cut is closed with |r.
function Dialect.fit(text, limit)
  limit = limit or MAX_TEXT
  if type(text) ~= "string" or #text <= limit then return text end
  local shielded, kept = shield(text)
  local pos, size, colour = 1, 0, false
  local cut, cutColour = 0, false      -- the longest prefix that fits
  local word, wordColour = 0, false    -- the longest that fits and ends before a space
  while pos <= #shielded do
    local a, b, digits = shielded:find(TOKEN_AT, pos)
    local piece
    if a then
      piece = restore(kept[tokenIndex(digits)] or "", kept)
    else
      piece, b = charAt(shielded, pos)
    end
    if piece:find("^%s$") and size + (colour and 2 or 0) <= limit then word, wordColour = pos - 1, colour end
    local nextColour = colour
    if a and piece:find("^|c") then nextColour = true elseif a and piece == "|r" then nextColour = false end
    local nextSize = size + #piece
    if nextSize + (nextColour and 2 or 0) > limit then break end
    size, colour = nextSize, nextColour
    cut, cutColour = b, colour
    pos = b + 1
  end
  local stop, open = cut, cutColour
  if word > 0 then stop, open = word, wordColour end
  local out = restore(shielded:sub(1, stop), kept):gsub("%s+$", "")
  if open then out = out .. "|r" end
  local last = #out
  while last > 0 and out:byte(last) == 124 do last = last - 1 end
  if (#out - last) % 2 == 1 then out = out:sub(1, -2) end
  return out
end

function Dialect.shielded(text, keep)
  if type(text) ~= "string" then return "", {} end
  return shield(text, keep)
end

function Dialect.restored(text, kept)
  if type(text) ~= "string" then return "" end
  return restore(text, kept or {})
end

-- Emote narration is written around the spoken words: "Aria touches her brow. 'Names first.'"
-- Only the words inside double quotes are speech. Straight and curly double quotes are both
-- understood; an unclosed quote runs to the end of the line, so a half-typed sentence still reads
-- as speech.
local QUOTE_PAIRS = { { open = '"', close = '"' }, { open = "“", close = "”" } }

-- A quote inside a chat link's display text (an item or quest whose name has one) belongs to the
-- link, not to the emote, so the scanner ignores anything the shield patterns cover.
local function protectedRanges(text)
  local ranges = {}
  for _, pattern in ipairs(SHIELDS) do
    local from = 1
    while true do
      local a, b = text:find(pattern, from)
      if not a then break end
      ranges[#ranges + 1] = { a, b }
      from = b + 1
    end
  end
  return ranges
end

local function protectedAt(ranges, at)
  for _, range in ipairs(ranges) do
    if at >= range[1] and at <= range[2] then return true end
  end
  return false
end

local function findQuote(text, from, ranges)
  local best, pair
  for _, candidate in ipairs(QUOTE_PAIRS) do
    local pos = from
    while true do
      local at = text:find(candidate.open, pos, true)
      if not at then break end
      if not protectedAt(ranges, at) then
        if not best or at < best then best, pair = at, candidate end
        break
      end
      pos = at + 1
    end
  end
  return best, pair
end

local function findClose(text, pair, from, ranges)
  local pos = from
  while true do
    local at = text:find(pair.close, pos, true)
    if not at then return nil end
    if not protectedAt(ranges, at) then return at end
    pos = at + 1
  end
end

-- Run transform over the quoted speech in an emote, leaving everything outside the quotes exactly
-- as written so other players can read what the character is doing. A line with no quotes is all
-- narration and comes back untouched. With whole, a changed line is not cut to a chat line (typed
-- chat sends the player's own text instead of a cut one).
function Dialect.quoted(text, transform, whole)
  if type(text) ~= "string" or text == "" or type(transform) ~= "function" then return text end
  if not text:find('"', 1, true) and not text:find("“", 1, true) then return text end
  local ranges = protectedRanges(text)
  local out, pos = {}, 1
  while true do
    local open, pair = findQuote(text, pos, ranges)
    if not open then break end
    local after = open + #pair.open
    local close = findClose(text, pair, after, ranges)
    out[#out + 1] = text:sub(pos, after - 1)
    out[#out + 1] = transform(text:sub(after, (close or #text + 1) - 1))
    if close then out[#out + 1] = pair.close end
    pos = close and (close + #pair.close) or (#text + 1)
  end
  out[#out + 1] = text:sub(pos)
  local result = table.concat(out)
  if result == text or whole then return result end
  return Dialect.fit(result)
end

-- A dialect's interject is a short saying it sometimes adds to a line as a sound of its own (the
-- moo dialect's "Moo."): { chance = percent at full strength, sayings = { ... } }. At most one goes
-- into a line, and none where the line already holds one of the sayings, in its text or in the part
-- typed before it (before, as in Dialect.apply), so "Rewrite as I type" adds no more than Enter.
-- The accent strength scales the chance. It follows a full stop, question or exclamation mark that
-- ends a sentence ("Well met. Mooo. Shall we?"), echoing that mark, or closes a line that ends on a
-- word ("let's go, moo"); a piece that ends in a space is still being typed, so it gets none there.
-- It runs on the shielded text, so it never lands inside a link, and a shouted line moos in capitals.

local function holdsSaying(text, sayings)
  if type(text) ~= "string" or text == "" then return false end
  local lower = text:lower()
  for _, saying in ipairs(sayings) do
    local pos = 1
    while true do
      local a, b = lower:find(saying, pos, true)
      if not a then break end
      -- A pun built on the saying ("moo-llo", "a-moo-zing") is a word of its own, not the saying.
      if wordBoundary(lower, a, b) and lower:sub(a - 1, a - 1) ~= "-" and lower:sub(b + 1, b + 1) ~= "-" then
        return true
      end
      pos = b + 1
    end
  end
  return false
end

-- Where a saying may go: after a sentence-ending mark that follows a letter (with that mark to
-- echo), and at the end of a line that ends on a word or a shielded span.
local function sayingSpots(text)
  local spots = {}
  local pos = 1
  while true do
    local a, b = text:find("[%.!%?]+", pos)
    if not a then break end
    local after = text:sub(b + 1, b + 1)
    if (after == "" or after:find("^%s")) and isLetter((charBefore(text, a))) then
      spots[#spots + 1] = { at = b, mark = text:sub(b, b) }
    end
    pos = b + 1
  end
  local last = text:sub(-1)
  if last:find("^[%w\2]$") or (last:byte() or 0) >= 128 and isLetter((charBefore(text, #text + 1))) then
    spots[#spots + 1] = { at = #text }
  end
  return spots
end

local function interject(text, rule, strength, before)
  if type(rule) ~= "table" or type(rule.sayings) ~= "table" or #rule.sayings == 0 then return text end
  local chance = tonumber(rule.chance) or 0
  if type(strength) == "number" and strength < 100 then chance = chance * strength / 100 end
  if chance <= 0 then return text end
  if holdsSaying(text, rule.sayings) or holdsSaying(before, rule.sayings) then return text end
  local spots = sayingSpots(text)
  if #spots == 0 or ns.random(100) > chance then return text end
  local spot = spots[ns.random(#spots)]
  local saying = rule.sayings[ns.random(#rule.sayings)]
  local letters = text:gsub(TOKEN_UNCAPTURED, ""):gsub("%A", "")
  local shouted = allCapitals(letters)
  if spot.mark then
    saying = capitalise(saying) .. spot.mark
    if shouted then saying = saying:upper() end
    return text:sub(1, spot.at) .. " " .. saying .. text:sub(spot.at + 1)
  end
  if shouted then saying = saying:upper() end
  return text .. ", " .. saying
end

-- A client or bot command (".gm on", "!roll") is left exactly as typed.
local function isCommand(text) return text:find("^[%.!]%a") ~= nil end

-- Whether a dialect is applied to a voice at all: a chosen built-in or the player's own dialect, or
-- (for voices made before the builder) words in the old one-box dictionary.
function Dialect.active(name, custom)
  if DIALECTS[name] and name ~= "none" then return true end
  return type(custom) == "string" and custom:gsub("%s", "") ~= ""
end

-- Apply a dialect to a resolved line. Only the spoken text is changed: emote tokens and variables
-- are resolved before this runs, and the result is cut to a chat line again. strength is the voice's
-- 0..100 accent strength (nil for full strength). words and sounds are the player's own rules from
-- the dialect builder (word/phrase rules and letter-sound rules); they are the "custom" dialect, so
-- they apply only when that dialect is chosen. A line that is a client or bot command (".gm on",
-- "!roll") is left as typed. before, when given, is what the line already holds ahead of text (the
-- words typed and rewritten so far): it is not changed, only read, so text goes on the sentence it
-- continues (a capitalized name there is a name, a lone "I" is not a sentence start).
-- Dialect.applyWhole does the same but never cuts the result. The speaker and the chat box split
-- a long line into chat messages after this returns.
function Dialect.applyWhole(text, name, custom, strength, words, sounds, before, keep)
  if type(text) ~= "string" or text == "" then return text end
  if type(strength) == "number" and strength <= 0 then return text end
  -- Token marker bytes in the input would be taken for shielded spans.
  if isCommand(text) or text:find("[\1\2]") then return text end
  if not DIALECTS[name] then name = "none" end
  if not Dialect.active(name, custom) then return text end
  local isCustom = name == "custom"
  local wordList, patternList, soundList, startList =
    dialectEntries(name, custom, isCustom and words or nil, isCustom and sounds or nil)
  local shielded, kept = shield(text, keep)
  contextMid, contextTail = false, ""
  if type(before) == "string" and before ~= "" then
    contextMid = not sentenceStart(before, #before + 1)
    contextTail = before:match("[^%s]*%s*$")
  end
  -- The sentence context is cleared even when the rewrite fails, so it never leaks into a later line.
  local ok, dialected = pcall(rewrite, shielded, wordList, patternList, strength, soundList, startList)
  contextMid, contextTail = false, ""
  if not ok then error(dialected, 0) end
  dialected = interject(dialected, DIALECTS[name].interject, strength, before)
  return restore(dialected, kept)
end

function Dialect.apply(text, name, custom, strength, words, sounds, before, keep)
  local result = Dialect.applyWhole(text, name, custom, strength, words, sounds, before, keep)
  -- A line the dialect left as it was goes back whole: it is cut only when the dialect made it.
  if result == text then return text end
  return Dialect.fit(result)
end

-- Speech effects -----------------------------------------------------------------------------------
-- What the body does to a voice, laid over the line after its dialect: drink slurs the words and a
-- bad wound breaks them up. Both run on the shielded text, so a link, color code, raid marker or
-- web address is never touched, and like letter sounds they leave names alone (Thrall stays Thrall).
-- Each change is rolled on its own; ns.random makes the rolls, so a line slurs a little differently
-- each time it is said.

-- Per drunk stage: the chance in a hundred that each "s" slurs to "sh", that a hiccup goes in, that
-- one word drags out its last vowel, and whether the line trails off.
local SLUR = {
  tipsy = { sh = 40, hic = 20 },
  drunk = { sh = 75, hic = 40, stretch = 25 },
  smashed = { sh = 100, hic = 60, stretch = 50, trail = true },
}
-- Per wound: the chance of a pause between two words (and how many at most), of a stammered word,
-- and whether the line trails off.
local FALTER = {
  hurt = { pause = 50, pauses = 1, stammer = 30 },
  badly = { pause = 100, pauses = 2, stammer = 60, trail = true },
}

local function rolls(chance)
  if type(chance) ~= "number" or chance <= 0 then return false end
  return chance >= 100 or ns.random(100) <= chance
end

-- The spaces that stand between two words ("a b", not "a, b" or "a *b"), as positions.
local function wordGaps(text)
  local out, pos = {}, 1
  while true do
    local at = text:find(" ", pos, true)
    if not at then break end
    if isLetter((charBefore(text, at))) and isLetter((charAt(text, at + 1))) then out[#out + 1] = at end
    pos = at + 1
  end
  return out
end

-- The plain words of the text that are not names: { a = first byte, b = last byte }. Only ASCII
-- letters count here, so a word in another script is never cut into.
local function plainWords(text)
  local out = {}
  for a, word in text:gmatch("()(%a+)") do
    local b = a + #word - 1
    if not wordCharBefore(text, a) and not wordCharAt(text, b + 1) and soundAllowed(text, a) then
      out[#out + 1] = { a = a, b = b }
    end
  end
  return out
end

-- Whether the letters around a run are capitals: a shouted word slurs in capitals.
local function shoutedRun(text, a, b)
  local before, after = text:sub(a - 1, a - 1), text:sub(b + 1, b + 1)
  return (before:find("%u") or after:find("%u") or (b > a and text:sub(a + 1, a + 1):find("%u"))) and true or false
end

local function slurSibilants(text, chance)
  local out, pos = {}, 1
  while true do
    local a, b = text:find("[sS]+", pos)
    if not a then break end
    out[#out + 1] = text:sub(pos, a - 1)
    local run = text:sub(a, b)
    local after = text:sub(b + 1, b + 1)
    if after ~= "h" and after ~= "H" and soundAllowed(text, a) and rolls(chance) then
      if run:sub(1, 1) == "S" then
        out[#out + 1] = shoutedRun(text, a, b) and "SH" or "Sh"
      else
        out[#out + 1] = "sh"
      end
    else
      out[#out + 1] = run
    end
    pos = b + 1
  end
  out[#out + 1] = text:sub(pos)
  return table.concat(out)
end

-- One word drags out its last vowel: "so" becomes "sooo".
local function stretch(text)
  local spots = {}
  for _, word in ipairs(plainWords(text)) do
    local last
    for i = word.a, word.b do
      if text:sub(i, i):find("[aeiouAEIOU]") then last = i end
    end
    -- A shouted word drags in capitals ("STOOOP"), any other in small letters ("Ooooh").
    if last then spots[#spots + 1] = { at = last, loud = not text:sub(word.a, word.b):find("%l") } end
  end
  if #spots == 0 then return text end
  local spot = spots[ns.random(#spots)]
  local at = spot.at
  local vowel = text:sub(at, at)
  if not spot.loud then vowel = vowel:lower() end
  return text:sub(1, at) .. vowel .. vowel .. text:sub(at + 1)
end

-- A word starts twice: "need" becomes "n-need", a lone "I" becomes "I-I".
local function stammer(text)
  local words = plainWords(text)
  if #words == 0 then return text end
  local word = words[ns.random(#words)]
  local first = text:sub(word.a, word.a)
  return text:sub(1, word.a - 1) .. first .. "-" .. text:sub(word.a)
end

-- Something said between two words, or after the line's last word when it has only one.
local function between(text, saying)
  local gaps = wordGaps(text)
  if #gaps == 0 then
    if isLetter((charBefore(text, #text + 1))) then return text .. " " .. saying end
    return text
  end
  local at = gaps[ns.random(#gaps)]
  return text:sub(1, at) .. saying .. " " .. text:sub(at + 1)
end

-- The line trails off: a closing full stop or exclamation mark becomes an ellipsis, and a line that
-- ends on a word gets one.
local function trailOff(text)
  if text:find("%.%.%.$") or text:find("%?$") then return text end
  if text:find("[%.!]$") then return (text:gsub("[%.!]+$", "...")) end
  if isLetter((charBefore(text, #text + 1))) then return text .. "..." end
  return text
end

local function slurred(text, stage)
  local rule = SLUR[stage]
  if not rule then return text end
  text = slurSibilants(text, rule.sh)
  if rolls(rule.stretch) then text = stretch(text) end
  if rolls(rule.hic) then text = between(text, "*hic*") end
  if rule.trail then text = trailOff(text) end
  return text
end

local function faltered(text, wound)
  local rule = FALTER[wound]
  if not rule then return text end
  for _ = 1, rule.pauses do
    if rolls(rule.pause) then
      local gaps = wordGaps(text)
      if #gaps == 0 then break end
      local at = gaps[ns.random(#gaps)]
      text = text:sub(1, at - 1) .. "... " .. text:sub(at + 1)
    end
  end
  if rolls(rule.stammer) then text = stammer(text) end
  if rule.trail then text = trailOff(text) end
  return text
end

-- Lay the speech effects over a line that has had its dialect: drunk is nil or "tipsy", "drunk" or
-- "smashed", wound is nil or "hurt" or "badly". A client or bot command (".gm on") is left as typed,
-- and the result is cut to a chat line again. keep is the voice's protected words. With whole, the
-- line is not cut (the splitter sends the rest).
function Dialect.affect(text, drunk, wound, keep, whole)
  if type(text) ~= "string" or text == "" then return text end
  if not SLUR[drunk] and not FALTER[wound] then return text end
  if isCommand(text) or text:find("[\1\2]") then return text end
  local shielded, kept = shield(text, keep)
  contextMid, contextTail = false, ""   -- no typed-before context: names are judged on this line alone
  local result = restore(faltered(slurred(shielded, drunk), wound), kept)
  if result == text or whole then return result end
  return Dialect.fit(result)
end

-- One speech habit on a voice: stutter, lisp, hiss or growl. level is 0 (off) through 3 (full).
-- Names, asides and keep-words are left as written. The line is not cut here.
local MANNER_CHANCE = { 25, 55, 100 }

local function stutterAt(text, word, level)
  local first = text:sub(word.a, word.a)
  local prefix = first .. "-"
  if level >= 3 then prefix = prefix .. prefix end
  return text:sub(1, word.a - 1) .. prefix .. text:sub(word.a)
end

-- A capital word is a name here, even at the start of a line, so a manner never slurs it.
local function habitAllowed(text, pos)
  if not soundAllowed(text, pos) then return false end
  local start = wordStart(text, pos)
  return not text:sub(start, start):find("%u")
end

local function lispText(text, chance)
  local out, pos = {}, 1
  while pos <= #text do
    local c = text:sub(pos, pos)
    local lower = c:lower()
    local after = text:sub(pos + 1, pos + 1)
    if (lower == "s" or lower == "z") and after:lower() ~= "h" and habitAllowed(text, pos) and rolls(chance) then
      if c:find("%u") and (after:find("%u") or text:sub(pos - 1, pos - 1):find("%u")) then
        out[#out + 1] = "TH"
      elseif c:find("%u") then
        out[#out + 1] = "Th"
      else
        out[#out + 1] = "th"
      end
    else
      out[#out + 1] = c
    end
    pos = pos + 1
  end
  return table.concat(out)
end

local function stretchRuns(text, class, extra, chance)
  local out, pos = {}, 1
  while true do
    local a, b = text:find(class .. "+", pos)
    if not a then break end
    out[#out + 1] = text:sub(pos, a - 1)
    local run = text:sub(a, b)
    if habitAllowed(text, a) and rolls(chance) then
      out[#out + 1] = run .. string.rep(run:sub(1, 1), extra)
    else
      out[#out + 1] = run
    end
    pos = b + 1
  end
  out[#out + 1] = text:sub(pos)
  return table.concat(out)
end

function Dialect.manner(text, kind, level, keep)
  if type(text) ~= "string" or text == "" then return text end
  level = math.floor(tonumber(level) or 0)
  if level < 1 or type(kind) ~= "string" or kind == "" or kind == "none" then return text end
  if isCommand(text) or text:find("[\1\2]") then return text end
  local chance = MANNER_CHANCE[level]
  if not chance then return text end
  local shielded, kept = shield(text, keep)
  contextMid, contextTail = false, ""
  local result = shielded
  if kind == "stutter" then
    local words = plainWords(result)
    for i = #words, 1, -1 do
      if rolls(chance) and habitAllowed(result, words[i].a) then result = stutterAt(result, words[i], level) end
    end
  elseif kind == "lisp" then
    result = lispText(result, chance)
  elseif kind == "hiss" then
    result = stretchRuns(result, "[sS]", level >= 3 and 2 or 1, chance)
  elseif kind == "growl" then
    result = stretchRuns(result, "[rR]", level >= 3 and 2 or 1, chance)
  else
    return text
  end
  return restore(result, kept)
end

-- Let a dialect addon translate the line when it publishes a usable translator. Different addons
-- expose different names; all are called with the text and must answer with a string. Mummer's own
-- dictionary still runs first, so a voice has its accent even with no such addon installed.
local HOOKS = {
  { table = "RPLingo", field = "Translate" },
  { table = "DialectChat", field = "Translate" },
  { table = "AccentChat", field = "Translate" },
  { table = "RPLingoAPI", field = "translate" },
  { table = "DialectsForever", field = "Translate" },
}

-- With whole, the translation is not cut to a chat line (as in Dialect.quoted).
function Dialect.external(text, whole)
  if type(text) ~= "string" or text == "" then return text end
  for _, hook in ipairs(HOOKS) do
    local root = rawget(_G, hook.table)
    local fn = type(root) == "table" and rawget(root, hook.field)
    if type(fn) == "function" then
      local ok, result = pcall(fn, text)
      if ok and type(result) == "string" and result ~= "" then
        if result == text or whole then return result end
        return Dialect.fit(result)
      end
    end
  end
  return text
end

ns.Dialect = Dialect
