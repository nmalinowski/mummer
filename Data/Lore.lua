local _, ns = ...

-- Zone lore: three short tales for each zone, keyed by the zone's English name as GetRealZoneText
-- gives it. Original text. Read by the {lore} variable and /mum lore. Keyed by locale like the
-- starter scenes; a locale without its own falls back to enUS. Lua 5.1 only.
ns.Data = ns.Data or {}

ns.Data.Lore = {
  enUS = {
    -- Eastern Kingdoms
    ["Elwynn Forest"] = {
      "Folk in Goldshire swear the kobolds of the old mines will fight you to the last over a single candle. Mind your light down there.",
      "The bells of Northshire Abbey have called the faithful of the Light for generations, and many a young paladin took their first vows within its walls.",
      "When the orcs first came through the Dark Portal, these green woods burned and Stormwind fell. The forest you see grew back over those old scars.",
    },
    ["Westfall"] = {
      "Westfall was once the breadbasket of Stormwind. Now many fields lie fallow, and old harvest golems clank through them with no honest farmer at the controls.",
      "The Defias Brotherhood began as stonemasons who rebuilt Stormwind and were never paid. Their anger runs deep, deep as the mines beneath Moonbrook.",
      "The People's Militia holds Sentinel Hill, farmers and laborers who took up arms when no one else came to defend these fields.",
    },
    ["Redridge Mountains"] = {
      "Lakeshire sits by the water under red cliffs, and its folk have long braced against the gnolls and orcs of the surrounding hills.",
      "The Blackrock orcs raid down from Stonewatch and the burning lands to the north. Keep an eye on the ridgelines when you travel here.",
      "Redridge takes its name from the rust-red stone of its peaks, and murlocs still crowd the shallows of Lake Everstill.",
    },
    ["Duskwood"] = {
      "Darkshire keeps its lamps lit all night, for the dead walk in Raven Hill and worgen prowl the dark woods beyond.",
      "Duskwood was once called Brightwood, a green and pleasant forest, before a darkness crept in. Some say it came from the tower of Karazhan to the east.",
      "The Night Watch guards Darkshire, ordinary folk who stand between the town and whatever howls beyond the treeline.",
    },
    ["Stranglethorn Vale"] = {
      "Booty Bay is carved into the jaws of a cove and ruled by goblin coin. Steamwheedle law keeps the peace, and blades stay sheathed in town.",
      "The ruins in this jungle belonged to the Gurubashi trolls, whose great empire fell apart after their priests called upon the blood god Hakkar.",
      "Hunters come from every corner of the world to stalk the tigers, raptors and panthers of this jungle. Not all of them go home.",
    },
    ["Dun Morogh"] = {
      "Snow never leaves these peaks. The dwarves of Ironforge have mined beneath them since the earliest days of their kingdom.",
      "When troggs overran Gnomeregan, the gnomes flooded their city with a toxic purge to drive them out. It failed, and the city still lies poisoned.",
      "Frostmane trolls haunt the frozen hills here, ice trolls who were warring with the dwarves over these mountains long before you or I were born.",
    },
    ["Loch Modan"] = {
      "The great Stonewrought Dam holds back the waters of the loch. Dwarves built it long ago, and they guard it closely still.",
      "Thelsamar is a quiet dwarven town known for its fishing, its ale and its stubborn defense against the troggs of the hills.",
      "Ogres of the Mo'grosh hold the northeastern hills, and the Stonesplinter troggs burrow through the south. Loch Modan is quieter than it looks, but not by much.",
    },
    ["Wetlands"] = {
      "Menethil Harbor was raised by the kings of Lordaeron and named for their royal line. Now it is the dwarves' gate to the sea.",
      "Grim Batol rises to the east. The Dragonmaw orcs once held the red dragons captive there, and that mountain is still shunned.",
      "The rains here never seem to stop, and the bogs are thick with crocolisks, raptors and Dragonmaw camps. Watch where you step.",
    },
    ["Arathi Highlands"] = {
      "Stromgarde was once a proud human kingdom, heir to ancient Arathor. Now its walls are split between ogres, trolls and the Syndicate.",
      "Thoradin's Wall still runs across these hills, raised in the days of Arathor, the first great kingdom of humankind.",
      "Arathi Basin is fought over by the League of Arathor and the Defilers, each claiming its farms, mines and mill as their own.",
    },
    ["Hillsbrad Foothills"] = {
      "Southshore and Tarren Mill have glared at each other across these hills for years, one flying the Alliance banner, the other the Horde.",
      "Durnholde Keep once held orcs captive after the Second War. It was there that the young Thrall was raised to fight as a gladiator.",
      "Alterac's fallen nobles formed the Syndicate, and their thieves still haunt the roads and farmsteads of Hillsbrad.",
    },
    ["Alterac Mountains"] = {
      "Alterac's king betrayed the Alliance to the Horde in the Second War. His kingdom was crushed for it, and its ruins still stand in the snow.",
      "The city of Dalaran lies at the edge of these mountains, sealed behind a great violet shield raised by its own wizards.",
      "Crushridge ogres have taken the ruins of Alterac City, and the Syndicate skulks through the cold passes around them.",
    },
    ["Tirisfal Glades"] = {
      "The ruins of Lordaeron's capital stand above the Undercity. Prince Arthas slew his own father in that throne room.",
      "The Scarlet Crusade holds a monastery at the eastern edge of Tirisfal, and they trust no one who is not one of their own.",
      "The ancient Guardians of Tirisfal took their name from these glades, where their secret order was first gathered.",
    },
    ["Silverpine Forest"] = {
      "An archmage of Dalaran summoned the worgen to Shadowfang Keep, and those beasts have haunted these woods ever since.",
      "The Forsaken hold the Sepulcher, a crypt turned stronghold, at the heart of this grey and misty forest.",
      "Pyrewood Village looks peaceful by day, but when night falls its folk become the very beasts that stalk Silverpine.",
    },
    ["The Hinterlands"] = {
      "The forest trolls of the Vilebranch still hold Jintha'Alor, a terraced city of stone deep in these hills.",
      "Aerie Peak is home to the Wildhammer dwarves, who ride gryphons into battle and keep to the old ways of their clan.",
      "The Revantusk trolls broke from their kin and stand with the Horde, keeping a village by the eastern shore.",
    },
    ["Western Plaguelands"] = {
      "Andorhal was the heart of the grain trade, and plagued grain shipped from there spread the Scourge across Lordaeron.",
      "Hearthglen stands under the Scarlet banner, its knights sworn to cleanse the plague by fire and steel.",
      "Scholomance, a school of necromancy, lies beneath Caer Darrow on the lake to the south. Few who enter its halls are students for long.",
    },
    ["Eastern Plaguelands"] = {
      "Stratholme was the great city where Arthas purged the plagued townsfolk. The Scourge and the Scarlets fight over its ruins now.",
      "Light's Hope Chapel stands on holy ground, and the Argent Dawn holds it against the dead that roam these lands.",
      "Tyr's Hand, on the eastern coast, is held by the Scarlet Crusade, who suffer no outsider within its walls.",
    },
    ["Badlands"] = {
      "Uldaman, an ancient titan vault, lies buried in these sunbaked hills, and the Explorers' League digs at its doors.",
      "Little grows in the Badlands but dust and stubborn scrub. Watch for the coyotes, the buzzards, and the ogres, troggs and Dark Iron raiders.",
      "Kargath is a Horde outpost carved into the cliffs, named for a chieftain of the Shattered Hand clan.",
    },
    ["Searing Gorge"] = {
      "Long ago a Dark Iron sorcerer called up the Firelord Ragnaros, and the fire that burst forth left this gorge a scar of ash and slag.",
      "Thorium Point is the Thorium Brotherhood's foothold, Dark Iron dwarves who broke from their masters in the mountain.",
      "The Cauldron at the gorge's heart is a vast pit worked by Dark Iron overseers and their slaves. Stay well clear of its edge.",
    },
    ["Burning Steppes"] = {
      "These lands were green once, until the Firelord's coming set them ablaze. They have smouldered ever since.",
      "Blackrock Mountain looms over the steppes, a fortress split between the Dark Iron dwarves below and the Blackrock orcs above.",
      "Black dragons soar over the steppes, for their brood keeps a lair in the upper spire of Blackrock Mountain.",
    },
    ["Swamp of Sorrows"] = {
      "The Temple of Atal'Hakkar lies sunken in a lake here. The green dragonflight drowned it to stop the troll priests' dark rites.",
      "Stonard, a Horde fortress, rises out of the mist in the heart of the swamp.",
      "Folk call it the Swamp of Sorrows for its endless mist and the gloom that hangs on every tree. Mind the crocolisks in the shallows.",
    },
    ["Blasted Lands"] = {
      "The Dark Portal stands here, the gate through which the orcs first came into Azeroth.",
      "Fel magic soured the ground around the Portal, and little grows in this red waste but twisted beasts.",
      "Nethergarde Keep was raised by the mages of Dalaran to keep watch over the Dark Portal.",
    },
    ["Deadwind Pass"] = {
      "Karazhan, the tower of the Guardian Medivh, stands in this pass. Its master is long gone, yet its halls are far from empty.",
      "Folk say the land here feels dead, as though something sleeps beneath it. Few creatures care to linger in Deadwind.",
      "Medivh opened the way for the orcs from that tower, driven by a darkness that had hidden within him since his birth.",
    },
    ["Eversong Woods"] = {
      "Eversong was the jewel of Quel'Thalas, its forests kept in endless spring by the magic of the high elves.",
      "The Scourge cut a dead path straight through these woods on its way to the Sunwell. Folk call it the Dead Scar.",
      "The blood elves took their new name to honor their fallen, after the Scourge struck down so many of their people.",
    },
    ["Ghostlands"] = {
      "Tranquillien stands at the edge of the Ghostlands, a town where the Forsaken and the blood elves keep watch together.",
      "The Ghostlands were once part of Eversong, until the Scourge passed through and left the forest grey and dying.",
      "The Amani trolls of Zul'Aman lurk to the east, enemies of the elves since the elves first came to these lands.",
    },
    ["Isle of Quel'Danas"] = {
      "The Sunwell was the font of the high elves' power. Arthas used it to raise Kel'Thuzad, and its waters were defiled.",
      "The Shattered Sun Offensive gathered on this isle to drive the Burning Legion back from the Sunwell.",
      "Magisters' Terrace stands on the isle's edge, once a seat of elven learning and magic.",
    },

    -- Kalimdor
    ["Durotar"] = {
      "Thrall named this land for his father, Durotan, when he led the orcs to a new home in Kalimdor.",
      "Sen'jin Village is home to the Darkspear trolls, who joined the Horde after Thrall helped them escape their island.",
      "The Burning Blade cult hides in the caves of Durotar. Between them and the scorpions, the canyons are best crossed quickly.",
    },
    ["The Barrens"] = {
      "The Crossroads sits where the great roads of the Barrens meet, and caravans have passed through it since the Horde first came.",
      "The Wailing Caverns are named for the moaning of the wind through them. Druids once went there hoping to heal the land.",
      "Ratchet is a goblin port, neutral ground where Horde and Alliance alike can trade and catch a boat to Booty Bay.",
    },
    ["Mulgore"] = {
      "Red Rocks is a sacred burial ground of the tauren. Walk softly there, for the ancestors rest close by.",
      "Bloodhoof Village is a peaceful place, but the Venture Company has come to dig into the land's riches.",
      "The kodo, the plainstrider and the swoop all roam Mulgore's grass, and the tauren honor the Earth Mother for every one.",
    },
    ["Teldrassil"] = {
      "Teldrassil was grown by the night elf druids after the Third War, a new World Tree meant to restore their lost immortality.",
      "The tree was planted without the blessing of the dragons, and the druids quietly worry over the corruption creeping into its creatures.",
      "Shadowglen, on the great tree, is where many young night elves first learn the ways of their people.",
    },
    ["Darkshore"] = {
      "Auberdine is the night elves' harbor on Darkshore, where ships sail to Teldrassil and to the Eastern Kingdoms.",
      "Old night elf ruins dot this coast, left from ages long past and now haunted by naga and worse.",
      "Darkshore's forest is beautiful and sombre, and the Blackwood furbolgs here have fallen to a strange corruption.",
    },
    ["Ashenvale"] = {
      "Ashenvale is the ancient forest of the night elves. Orcs first came here to cut its trees, and much blood was spilled over it.",
      "Grom Hellscream slew the demigod Cenarius in this forest, and later freed his people from the demon's blood.",
      "Warsong Gulch is still fought over by the Silverwing Sentinels and the Warsong Outriders.",
    },
    ["Stonetalon Mountains"] = {
      "Stonetalon Peak is sacred to the druids, the tallest point in these mountains.",
      "The Venture Company is stripping the forests here bare, and the Windshear Crag bears the scars.",
      "Harpies nest in the high crags of Stonetalon. Their screams carry far on the mountain wind.",
    },
    ["Desolace"] = {
      "Desolace is a dry, bone-strewn land. The old kodo come here to die, and their skeletons lie in a vast graveyard.",
      "The centaur clans of Desolace fight each other without end, and the Magram and Gelkis share nothing but hatred.",
      "Maraudon is sacred to the centaur, said to hold the grave of Zaetar, son of Cenarius, from whom the centaur descend.",
    },
    ["Thousand Needles"] = {
      "The Needles are tall stone spires rising from the canyon floor, and the Shimmering Flats lie white and dry to the east.",
      "Goblins and gnomes race their machines across the Shimmering Flats, and the crowds cheer louder than the engines.",
      "Freewind Post sits atop a spire, reached by lift, and the tauren there keep watch on the centaur below.",
    },
    ["Feralas"] = {
      "Feralas is a land of ancient trees and endless rain, home to giants, yetis and the ruins of Dire Maul.",
      "Dire Maul was once Eldre'Thalas, a city of the Highborne. Ogres and satyrs prowl its halls now.",
      "Feathermoon Stronghold stands on an island off the coast, the night elves' watch over Feralas.",
    },
    ["Dustwallow Marsh"] = {
      "Theramore Isle is the city Jaina Proudmoore founded after the Third War, a haven for humans in Kalimdor.",
      "Onyxia's Lair lies in the south of the marsh, and the black dragon's brood haunts the Wyrmbog around it.",
      "Crocolisks, raptors and murlocs fill the bogs of Dustwallow, and fog rolls in off the sea most mornings.",
    },
    ["Tanaris"] = {
      "Gadgetzan is the goblin town of the desert, where Steamwheedle bruisers keep the peace for anyone who pays.",
      "The Caverns of Time lie hidden in the desert. The bronze dragons there guard the flow of history itself.",
      "Zul'Farrak, a city of sand trolls, rises from the dunes in the northwest. Few outsiders who wander in return.",
    },
    ["Un'Goro Crater"] = {
      "Un'Goro is a sunken crater of steaming jungle, devilsaurs and strange crystals. Step inside and the world feels young again.",
      "Old titan pylons stand in the crater, and scholars still argue over what they were built to do.",
      "Marshal's Refuge is a camp of folk who came for the crater's crystals and found more danger than they wanted.",
    },
    ["Silithus"] = {
      "Silithus is the land of the silithid, insect swarms that boil up from their hives across the desert.",
      "A thousand years ago, in the War of the Shifting Sands, the night elves sealed the qiraji behind a great wall here.",
      "Cenarion Hold stands in the middle of Silithus, where the druids watch the hives and the Twilight cultists alike.",
    },
    ["Felwood"] = {
      "Felwood was once part of the night elves' great forest, before the demons of the Third War poisoned it.",
      "The waters of Felwood run green with fel, and the Deadwood furbolgs have fallen to madness.",
      "The Timbermaw furbolgs hold the northern pass and have not fallen to the corruption around them.",
    },
    ["Winterspring"] = {
      "Everlook is a goblin town in the snow, a warm hearth in Winterspring's long cold.",
      "Mount Hyjal rises nearby, where the night elves and their allies stood against Archimonde at the end of the Third War.",
      "Frostsabers stalk the snows here, and the Winterfall furbolgs have turned savage.",
    },
    ["Moonglade"] = {
      "Moonglade is sacred to the druids of the Cenarion Circle, and Nighthaven welcomes druids of every race.",
      "Each year at the Lunar Festival, folk gather in Moonglade to honor their elders.",
      "Lake Elune'ara lies at the heart of the glade, named for the moon goddess Elune.",
    },
    ["Azshara"] = {
      "Azshara bears the name of the queen whose folly brought the Sundering. The ruins of her people's cities still line this coast.",
      "The ruins of Eldarath and the old Highborne halls stand along the shore, haunted by naga and satyrs.",
      "Azshara's forests burn red and gold all year round, as though autumn never left.",
    },
    ["Azuremyst Isle"] = {
      "The draenei came to Azeroth when their ship, the Exodar, crashed upon this isle.",
      "Crystals from the wreck are scattered across Azuremyst, and their power has twisted some of the wildlife.",
      "Ammen Vale is where many draenei first set foot on Azeroth after the crash.",
    },
    ["Bloodmyst Isle"] = {
      "Bloodmyst takes its name from the red crystals of the Exodar's wreck, which stained the isle and its waters crimson.",
      "Blood elves of the Sun Fury keep a watch on this isle, and the draenei suspect they had a hand in the crash.",
      "Blood Watch is the draenei outpost on the isle, guarding against satyrs, naga and the creatures warped by the crash.",
    },

    -- Capitals
    ["Stormwind City"] = {
      "Stormwind was burned to the ground in the First War, then rebuilt stone by stone after the Second.",
      "The Cathedral of Light stands in the heart of the city, the seat of the Church of the Holy Light.",
      "The Stockade holds Stormwind's worst criminals, though riots inside it are not unheard of.",
    },
    ["Ironforge"] = {
      "Ironforge was carved into the heart of a mountain in Khaz Modan, and the Great Forge at its center never goes cold.",
      "The Hall of Explorers houses the Explorers' League, who seek the titans' secrets in ruins across the world.",
      "The Deeprun Tram runs under the earth from Ironforge to Stormwind, a marvel of gnomish engineering.",
    },
    ["Darnassus"] = {
      "Darnassus is built atop the World Tree Teldrassil, the capital of the night elves since the Third War.",
      "The Temple of the Moon is where the Sisters of Elune pray, and Tyrande Whisperwind leads them.",
      "The Cenarion Enclave is home to the druids of Darnassus, where the teachings of Cenarius are kept.",
    },
    ["Orgrimmar"] = {
      "Orgrimmar was named for Orgrim Doomhammer, the warchief who passed his armor and hammer to Thrall.",
      "The Cleft of Shadow lies deep in the city, a dark corner where warlocks and rogues keep their own counsel.",
      "Ragefire Chasm lies beneath the city, a fiery cavern where troggs and cultists have made their lair.",
    },
    ["Thunder Bluff"] = {
      "Thunder Bluff rises on high mesas joined by rope bridges, the home of the tauren.",
      "Cairne Bloodhoof brought the tauren to these mesas with the help of the orcs, ending their long years of wandering.",
      "The Elder Rise, the Spirit Rise and the Hunter Rise each have their own keepers, and lifts carry folk up from the plains.",
    },
    ["Undercity"] = {
      "The Undercity lies in the old crypts and sewers beneath Lordaeron's capital, now home to the Forsaken.",
      "Sylvanas Windrunner leads the Forsaken from the Royal Quarter, after breaking free of the Lich King's will.",
      "The Royal Apothecary Society works in the city's depths, brewing a new plague meant for the Scourge.",
    },
    ["Silvermoon City"] = {
      "Only part of Silvermoon has been restored since the Scourge's attack. The rest lies in ruin behind its walls.",
      "The blood elves keep their city bright with magic, from enchanted brooms that sweep its streets to its glowing lamps.",
      "Regent Lord Lor'themar Theron governs Silvermoon while the prince is away in Outland.",
    },
    ["The Exodar"] = {
      "The Exodar was once a naaru vessel, and the draenei fled across the stars aboard it before it crashed here.",
      "Velen the Prophet leads the draenei from the Vault of Lights, where the naaru O'ros dwells.",
      "The draenei have fled the Burning Legion for thousands of years, ever since they refused the offer of Sargeras.",
    },
    ["Shattrath City"] = {
      "Shattrath was once a great draenei city, ruined by the orcs and rebuilt under the guidance of the naaru.",
      "The Aldor and the Scryers share Shattrath uneasily, one sworn to the naaru, the other made of blood elves who left Kael'thas.",
      "A'dal the naaru hovers in the Terrace of Light, and its presence keeps the city safe.",
    },
    ["Dalaran"] = {
      "Dalaran was lifted from the shores of Lordamere Lake and carried to Northrend by its wizards to face the Lich King and Malygos.",
      "The Kirin Tor rule Dalaran from the Violet Citadel, and every corner of the city hums with magic.",
      "The Underbelly runs beneath Dalaran's streets, a sewer full of rogues, rats and those the Kirin Tor would rather not see.",
    },

    -- Outland
    ["Hellfire Peninsula"] = {
      "Hellfire Citadel was the stronghold of the old Horde, and fel orcs still pour from its gates.",
      "The Dark Portal stands on this side too, and Honor Hold and Thrallmar both guard against the Legion's armies.",
      "The ground here is red and cracked, scarred by the demon magic that tore Draenor apart.",
    },
    ["Zangarmarsh"] = {
      "Zangarmarsh is a swamp of giant mushrooms, glowing blue under the Outland sky.",
      "The naga of Coilfang drain the marsh's waters, and the Cenarion Expedition works hard to stop them.",
      "The Sporeggar are mushroom folk who live peaceably in the marsh, if you can earn their trust.",
    },
    ["Terokkar Forest"] = {
      "Shattrath lies at the edge of Terokkar, and the forest's southern half gives way to the Bone Wastes.",
      "Auchindoun was a holy burial place of the draenei, until a great blast tore it open and blighted the land around it.",
      "The arakkoa of Terokkar keep high nests in the trees, and their shadow-priests are not to be trifled with.",
    },
    ["Nagrand"] = {
      "Nagrand's floating islands drift above some of the greenest grasslands left in Outland.",
      "Garadar is home to the Mag'har, orcs who never drank the demon's blood.",
      "Telaar is home to the Kurenai, broken draenei who have risen above their fate.",
    },
    ["Blade's Edge Mountains"] = {
      "Blade's Edge is named for the knife-sharp peaks that rise on every side, and the ogres here are many and mean.",
      "Gruul the Dragonkiller rules a lair in these mountains, and the gronn are said to be the forefathers of the ogres.",
      "Sylvanaar and Thunderlord Stronghold face each other across the mountains, while Toshley's Station hides in the south.",
    },
    ["Netherstorm"] = {
      "Netherstorm is a land torn by the twisting nether, where the earth itself floats in pieces above the void.",
      "Kael'thas's blood elves built manaforges here to drain the land's energy, and Tempest Keep floats above it all.",
      "Area 52 is a goblin town on the edge of the storm, and they will trade with anyone who has coin.",
    },
    ["Shadowmoon Valley"] = {
      "Shadowmoon Valley was once a green home for the orc clans, before fel magic seared it to ash and lava.",
      "The Black Temple, once the draenei temple of Karabor, is now the seat of Illidan Stormrage.",
      "Wildhammer Stronghold and Shadowmoon Village hold out against demons and Illidan's forces in the valley.",
    },

    -- Northrend
    ["Borean Tundra"] = {
      "Valiance Keep and Warsong Hold were raised on this cold coast when the Alliance and Horde came to fight the Lich King.",
      "The Nexus, home of the blue dragonflight, stands in the north of the tundra, and Malygos rages within.",
      "The tuskarr fish these icy shores, and they welcome any traveler who helps them through hard times.",
    },
    ["Howling Fjord"] = {
      "Valgarde was raised by Alliance settlers, while the Forsaken built Vengeance Landing further up the fjord.",
      "The vrykul of Utgarde Keep are giants of a sort, fierce warriors who have sworn themselves to the Lich King.",
      "Cliffs fall straight into the sea here, and the wind in the fjord's deep gorges howls like wolves.",
    },
    ["Dragonblight"] = {
      "Dragonblight is where the dragons of Azeroth come to die. Their bones lie scattered across the snow.",
      "Wyrmrest Temple stands at the heart of the blight, where the dragonflights meet.",
      "Naxxramas hovers over the eastern blight, and the Scourge gathers beneath its shadow.",
    },
    ["Grizzly Hills"] = {
      "Tall pines and great bears fill the Grizzly Hills, and the furbolgs of Grizzlemaw keep their own ways.",
      "Drak'Tharon Keep, at the edge of the hills, was a troll fortress before the Scourge claimed it.",
      "Amberpine Lodge and Conquest Hold stand on opposite sides of the hills, and the lumber camps between them are fought over.",
    },
    ["Zul'Drak"] = {
      "Zul'Drak was the empire of the Drakkari ice trolls, who now slay their own gods to steal their power.",
      "Gundrak, the Drakkari capital, lies at the edge of the land, where the trolls wage a desperate war against the Scourge.",
      "The Argent Crusade fights from the Argent Stand, holding the line in Zul'Drak against the dead.",
    },
    ["Sholazar Basin"] = {
      "Sholazar Basin is a warm green jungle tucked into the frozen north, kept alive by the titans' ancient work.",
      "The Oracles and the Frenzyheart, two tribes of the basin, are locked in a feud that never seems to end.",
      "Hunters come to Sholazar for its great beasts, and a famous hunter keeps a camp in the jungle.",
    },
    ["Crystalsong Forest"] = {
      "The trees of Crystalsong were turned to crystal by the blue dragons' magic in an ancient war.",
      "Dalaran hovers above this forest, and the Violet Stand watches over the crystal woods below.",
      "The glassy trees hum softly when the wind passes. It is a quiet place, but not a lifeless one.",
    },
    ["The Storm Peaks"] = {
      "The Storm Peaks are home to Ulduar, a great titan city, and its secrets run deeper than anyone guessed.",
      "Brunnhildar Village is home to vrykul women who tame and ride the proto-drakes of the peaks.",
      "The Sons of Hodir are frost giants who honor the titan keeper Hodir, high in the frozen heights.",
    },
    ["Icecrown"] = {
      "Icecrown Citadel stands at the top of the world, the fortress of the Lich King himself.",
      "The Argent Crusade and the Knights of the Ebon Blade press the Scourge from all sides in Icecrown.",
      "The Frozen Throne sits atop Icecrown Glacier, where the Lich King was born from the spirit of Ner'zhul.",
    },
    ["Wintergrasp"] = {
      "Wintergrasp Fortress changes hands again and again, as the Alliance and Horde fight for control of the lake.",
      "The titans built the Vault of Archavon beneath Wintergrasp, and whoever holds the fortress may enter it.",
      "Siege engines roll across the snow here, and the frozen lake has seen battle after battle.",
    },

    -- Pandaria
    ["The Jade Forest"] = {
      "The Jade Forest was the first part of Pandaria that the Alliance and Horde saw when the mists lifted.",
      "The Temple of the Jade Serpent honors Yu'lon, the Celestial of wisdom.",
      "The jinyu of the rivers and the hozen of the trees have been rivals here for longer than either can remember.",
    },
    ["Valley of the Four Winds"] = {
      "The Valley of the Four Winds is the breadbasket of Pandaria, and Halfhill is the heart of its farms.",
      "Stormstout Brewery stands in the valley, famous for its brews and infamous for its hozen and virmen troubles.",
      "Virmen are the bane of every farm in the valley, digging up carrots and turnips faster than they can grow.",
    },
    ["Krasarang Wilds"] = {
      "The Temple of the Red Crane stands in Krasarang, home of Chi-Ji, the Celestial of hope.",
      "Old ruins of the mogu and the pandaren lie overgrown in these wild coastal jungles.",
      "Lion's Landing and Domination Point face each other on the southern coast of Krasarang.",
    },
    ["Kun-Lai Summit"] = {
      "Kun-Lai's peaks are cold and high, and the Shado-Pan train in their monastery among the mountains.",
      "The White Tiger Temple, home of Xuen, the Celestial of strength, stands on the summit's slopes.",
      "Yaungol came over the Serpent's Spine into Kun-Lai, driven from their homes by the mantid.",
    },
    ["Townlong Steppes"] = {
      "Townlong lies beyond the Serpent's Spine, the great wall built to keep the mantid out of Pandaria.",
      "The yaungol of Townlong are a hardy folk, though many have been driven from their lands by the mantid swarm.",
      "The Shado-Pan Garrison stands on the steppes, holding the line against the mantid.",
    },
    ["Dread Wastes"] = {
      "The Dread Wastes are the heart of the mantid empire, and the great Heart of Fear rises within them.",
      "The Klaxxi are mantid elders who seek to cast down their corrupted empress.",
      "Huge kypari trees tower over these wastes, and the mantid draw much of their strength from the amber sap.",
    },
    ["Vale of Eternal Blossoms"] = {
      "The Vale of Eternal Blossoms is sacred ground, home of the Mogu'shan Palace and the Golden Pagoda.",
      "The mogu once ruled Pandaria from the Vale, until the pandaren rose up and threw off their chains.",
      "The Alliance and Horde each keep a shrine here, the Shrine of Seven Stars and the Shrine of Two Moons.",
    },
  },
}

-- The lore journal's order: each region and its zones, as listed above.
ns.Data.LoreRegions = {
  { key = "EASTERN_KINGDOMS", zones = {
    "Elwynn Forest",
    "Westfall",
    "Redridge Mountains",
    "Duskwood",
    "Stranglethorn Vale",
    "Dun Morogh",
    "Loch Modan",
    "Wetlands",
    "Arathi Highlands",
    "Hillsbrad Foothills",
    "Alterac Mountains",
    "Tirisfal Glades",
    "Silverpine Forest",
    "The Hinterlands",
    "Western Plaguelands",
    "Eastern Plaguelands",
    "Badlands",
    "Searing Gorge",
    "Burning Steppes",
    "Swamp of Sorrows",
    "Blasted Lands",
    "Deadwind Pass",
    "Eversong Woods",
    "Ghostlands",
    "Isle of Quel'Danas",
  } },
  { key = "KALIMDOR", zones = {
    "Durotar",
    "The Barrens",
    "Mulgore",
    "Teldrassil",
    "Darkshore",
    "Ashenvale",
    "Stonetalon Mountains",
    "Desolace",
    "Thousand Needles",
    "Feralas",
    "Dustwallow Marsh",
    "Tanaris",
    "Un'Goro Crater",
    "Silithus",
    "Felwood",
    "Winterspring",
    "Moonglade",
    "Azshara",
    "Azuremyst Isle",
    "Bloodmyst Isle",
  } },
  { key = "CAPITALS", zones = {
    "Stormwind City",
    "Ironforge",
    "Darnassus",
    "Orgrimmar",
    "Thunder Bluff",
    "Undercity",
    "Silvermoon City",
    "The Exodar",
    "Shattrath City",
    "Dalaran",
  } },
  { key = "OUTLAND", zones = {
    "Hellfire Peninsula",
    "Zangarmarsh",
    "Terokkar Forest",
    "Nagrand",
    "Blade's Edge Mountains",
    "Netherstorm",
    "Shadowmoon Valley",
  } },
  { key = "NORTHREND", zones = {
    "Borean Tundra",
    "Howling Fjord",
    "Dragonblight",
    "Grizzly Hills",
    "Zul'Drak",
    "Sholazar Basin",
    "Crystalsong Forest",
    "The Storm Peaks",
    "Icecrown",
    "Wintergrasp",
  } },
  { key = "PANDARIA", zones = {
    "The Jade Forest",
    "Valley of the Four Winds",
    "Krasarang Wilds",
    "Kun-Lai Summit",
    "Townlong Steppes",
    "Dread Wastes",
    "Vale of Eternal Blossoms",
  } },
}
