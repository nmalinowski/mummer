local _, ns = ...

-- Race-and-class combination presets. One scene per character, made at voice creation from the
-- character's race entry here: five lines in the race's voice with {class} replaced by the class's
-- own name on this client, played on login. Because it is built from the character's actual race
-- and class, no impossible combination can be made; a race with no entry here (one a client adds
-- later) simply gets no combo scene. Keyed by race token like Data/Races.lua; the lines are
-- gender-neutral. Original text. Lua 5.1 only.
ns.Data = ns.Data or {}

ns.Data.Combos = {
  enUS = {
    races = {
      Troll = { epithet = "Darkspear", lines = {
        "A Darkspear {class} rises with the light, counting blessings and debts in the same breath.",
        "The Darkspear {class} walks the camp at dawn, whispering to the ancestors as the tribe wakes.",
        "A Darkspear {class} checks the kit twice — once for the road, once for the spirits.",
        "The {class} of the Darkspear stands watch while the village sleeps, patient as carved wood.",
        "A Darkspear {class} greets the new day like an old creditor: politely, and without flinching.",
      } },
      Orc = { epithet = "Orcish", lines = {
        "An orcish {class} rises before the sun, ready for whatever the day demands.",
        "The orcish {class} stamps the dust from heavy boots and faces the morning head-on.",
        "A {class} of the orcs checks every piece of gear by feel, the way the elders taught.",
        "The orcish {class} stands watch over the camp, unhurried and unbreakable.",
        "An orcish {class} greets the dawn with a grunt and a plan.",
      } },
      Scourge = { epithet = "Forsaken", lines = {
        "A Forsaken {class} rises from stillness, the day no heavier than any other.",
        "The Forsaken {class} walks the gray camp like someone reading a ledger no one else can see.",
        "A {class} of the Forsaken checks a rotting kit with professional care.",
        "The Forsaken {class} keeps watch while the living sleep, patient as the grave.",
        "A Forsaken {class} greets the dawn without warmth, and without complaint.",
      } },
      Tauren = { epithet = "Tauren", lines = {
        "A tauren {class} rises with the sun, grateful for another day on the plains.",
        "The tauren {class} walks the camp slowly, greeting elders and calves alike.",
        "A {class} of the tauren checks totem and resolve in the same motion.",
        "The tauren {class} stands watch over the herd, steady as the Earthmother.",
        "A tauren {class} bows to the rising sun and begins the day\'s work.",
      } },
      BloodElf = { epithet = "Sin'dorei", lines = {
        "A sin\'dorei {class} rises in perfect posture, morning light catching the arcane glow.",
        "The sin\'dorei {class} inspects the reflection in the fountain. Flawless, as expected.",
        "A {class} of the sin\'dorei begins the day with poise, as all days should begin.",
        "The sin\'dorei {class} surveys the camp from a cool, elegant height.",
        "A sin\'dorei {class} greets the dawn like an audience graciously permitted.",
      } },
      NightElf = { epithet = "Kaldorei", lines = {
        "A kaldorei {class} wakes beneath the canopy, listening to Elune\'s forest breathe.",
        "The kaldorei {class} walks the grove path softly, a sentinel finding a post.",
        "A {class} of the kaldorei checks the treeline the way the ancestors taught.",
        "The kaldorei {class} keeps watch in the hush before dawn, still as a statue.",
        "A kaldorei {class} greets Elune\'s fading light with a quiet bow.",
      } },
      Human = { epithet = "Human", lines = {
        "A human {class} rises at dawn, boots polished and resolve the same.",
        "The human {class} walks patrol of the camp with a soldier\'s tidy gait.",
        "A {class} of the human lands checks the kit by lantern light, methodical as ever.",
        "The human {class} stands watch, whistling nothing, missing nothing.",
        "A human {class} greets the morning like a duty gladly half-done already.",
      } },
      Dwarf = { epithet = "Dwarven", lines = {
        "A dwarven {class} rises grumbling at the cold, already arguing with the day.",
        "The dwarven {class} stamps warmth back into cold boots and shoulders the pack.",
        "A {class} of the dwarves checks every strap twice. Old habits, good habits.",
        "The dwarven {class} takes the morning watch with a tankard and a scowl for the wind.",
        "A dwarven {class} greets the dawn like an old sparring partner: respectfully, and ready.",
      } },
      Gnome = { epithet = "Gnomish", lines = {
        "A gnomish {class} springs awake at full invention-speed, three projects already underway.",
        "The gnomish {class} bounces through camp checking gauges, dials and breakfast in one circuit.",
        "A {class} of the gnomes tightens twelve bolts before finishing one yawn.",
        "The gnomish {class} patrols the camp inventing improvements along the way.",
        "A gnomish {class} greets the sunrise with a salute to the newest gadget.",
      } },
      Draenei = { epithet = "Draenei", lines = {
        "A draenei {class} rises in the Light\'s first glow, grateful and unhurried.",
        "The draenei {class} walks the crystal shore whispering thanks to the Naaru.",
        "A {class} of the draenei checks old wounds and the world\'s, in that order.",
        "The draenei {class} keeps watch over the sleeping camp like a lighthouse keeper.",
        "A draenei {class} greets the dawn with bowed head and open hands.",
      } },
      Worgen = { epithet = "Gilnean", lines = {
        "A Gilnean {class} rises with the fog, sniffing out the day\'s dangers early.",
        "The Gilnean {class} walks the camp\'s edge where the mist is thickest, claws flexing.",
        "A {class} of Gilneas checks the perimeter twice. Old curse, old habits.",
        "The Gilnean {class} keeps the dawn watch, ears pricked at every sound.",
        "A Gilnean {class} shakes fog from a shaggy coat and faces the gray morning.",
      } },
      Goblin = { epithet = "Goblin", lines = {
        "A goblin {class} wakes already calculating. Time is money, even at dawn.",
        "The goblin {class} checks the till before checking the sky. Priorities.",
        "A {class} of the goblin cartels oils the gear and grins at the new day\'s margins.",
        "The goblin {class} patrols the shopfront counting coins and opportunities.",
        "A goblin {class} greets the sunrise like a fresh shipment: with greedy delight.",
      } },
      Pandaren = { epithet = "Pandaren", lines = {
        "A pandaren {class} rises with a stretch and a kettle already singing.",
        "The pandaren {class} walks the camp pouring tea for whoever is awake to receive it.",
        "A {class} of the pandaren checks for balance — inner first, then the road\'s.",
        "The pandaren {class} keeps the morning watch with unhurried grace.",
        "A pandaren {class} greets the dawn by bowing to the mountains, kettle in hand.",
      } },
      Nightborne = { epithet = "Nightborne", lines = {
        "A nightborne {class} surfaces into the evening\'s first light, immaculate as ever.",
        "The nightborne {class} surveys the camp\'s arrangements with a connoisseur\'s eye.",
        "A {class} of the Nightborne checks arcane reserves the way others check a reflection.",
        "The nightborne {class} takes the twilight watch in perfect, silent posture.",
        "A nightborne {class} greets the rising lamps of Suramar with a courtier\'s nod.",
      } },
      VoidElf = { epithet = "Ren\'dorei", lines = {
        "A ren\'dorei {class} wakes folded in shadow, listening to the whispers settle.",
        "The ren\'dorei {class} walks the camp\'s edge where the veil is thinnest.",
        "A {class} of the ren\'dorei checks the rift\'s mood before checking any other.",
        "The ren\'dorei {class} keeps watch from the dark, where the best work gets done.",
        "A ren\'dorei {class} greets the dawn like a rumor it would rather not hear repeated.",
      } },
      LightforgedDraenei = { epithet = "Lightforged", lines = {
        "A lightforged {class} rises already burning bright, first prayer already spoken.",
        "The lightforged {class} inspects war-forged gear by holy firelight.",
        "A {class} of the Lightforged checks blade\'s edge and faith\'s in one motion.",
        "The lightforged {class} takes the dawn watch blazing, unblinking.",
        "A lightforged {class} greets the sunrise like a returning comrade-in-arms.",
      } },
      HighmountainTauren = { epithet = "Highmountain", lines = {
        "A Highmountain {class} rises under the great peaks, breathing thin, clean air.",
        "The Highmountain {class} walks the trail testing the wind the way the ancestors did.",
        "A {class} of Highmountain checks horns, kit, and the weather — in that order.",
        "The Highmountain {class} keeps watch from the high pass, patient as stone.",
        "A Highmountain {class} greets the dawn over a sea of summits.",
      } },
      MagharOrc = { epithet = "Mag\'har", lines = {
        "A Mag\'har {class} rises in the old way, honoring the ancestors before the day\'s work.",
        "The Mag\'har {class} stamps the dust flat and squares both shoulders to the morning.",
        "A {class} of the Mag\'har checks every weapon with a lifetime\'s habit of care.",
        "The Mag\'har {class} stands watch over the camp, brown and unbroken.",
        "A Mag\'har {class} greets the dawn the way Draenor taught: head up, eyes open.",
      } },
      ZandalariTroll = { epithet = "Zandalari", lines = {
        "A Zandalari {class} rises in golden light, blessing de loa before de tribe.",
        "De Zandalari {class} walks de terrace, regal even at dis early hour, mon.",
        "A {class} of Zandalar checks de regalia de way kings check their crowns: often.",
        "De Zandalari {class} keeps watch over de city, proud and patient as de pyramid.",
        "A Zandalari {class} greets de sun as an old friend expected for breakfast, mon.",
      } },
      KulTiran = { epithet = "Kul Tiran", lines = {
        "A Kul Tiran {class} rises to gull-cries and salt air, already weather-eyeing the horizon.",
        "The Kul Tiran {class} walks the docks checking knots, tides and tempers in one pass.",
        "A {class} of Kul Tiras checks the gear like a captain checks a crew: no shortcuts.",
        "The Kul Tiran {class} takes the morning watch leaning on the rail, watching the Sound.",
        "A Kul Tiran {class} greets the dawn with a captain\'s nod to the sea.",
      } },
      Mechagnome = { epithet = "Mechagnome", lines = {
        "A mechagnome {class} powers up with a chirp: diagnostics optimal, day initiated.",
        "The mechagnome {class} runs morning calibration while the camp still sleeps.",
        "A {class} of the mechagnomes checks servos, optics and resolve in sequence.",
        "The mechagnome {class} keeps watch with sensors sweeping at optimal intervals.",
        "A mechagnome {class} greets the sunrise with a salute and a systems check.",
      } },
      Dracthyr = { epithet = "Dracthyr", lines = {
        "A dracthyr {class} rises on the ash wind, wings folding as the day begins.",
        "The dracthyr {class} surveys the reach from a high rock, ancient eyes missing nothing.",
        "A {class} of the dracthyr checks scales, claws and resolve in one practiced motion.",
        "The dracthyr {class} keeps the dawn watch above the camp, motionless as a monument.",
        "A dracthyr {class} greets the first light with a slow, assessing gaze.",
      } },
      EarthenDwarf = { epithet = "Earthen", lines = {
        "An earthen {class} rises from stillness, charge renewed, duty unchanged.",
        "The earthen {class} inspects the site with a stonemason\'s patience.",
        "A {class} of the earthen checks the walls the way others check the sky.",
        "The earthen {class} holds the watch like bedrock: silent, present, immovable.",
        "An earthen {class} greets the dawn already at the post. It was never truly left.",
      } },
      Skyborne = { epithet = "Skyborne", lines = {
        "A Skyborne {class} rises with the drift, greeting the wind before the sun.",
        "The Skyborne {class} walks the isle\'s edge testing currents with a raised hand.",
        "A {class} of the Skyborne checks wing and kit against the morning breeze.",
        "The Skyborne {class} keeps watch over the cloud-sea, still as a statue, though no statue.",
        "A Skyborne {class} greets the dawn like a tailwind: welcome, and overdue.",
      } },
      DarkIronDwarf = { epithet = "Dark Iron", lines = {
        "A Dark Iron {class} rises to the glow of the forge, already sweating and pleased about it.",
        "The Dark Iron {class} walks the camp checking every fire is burning hot enough.",
        "A {class} of the Dark Iron clan checks the gear the way a smith checks a fresh casting.",
        "The Dark Iron {class} keeps watch by the embers, stubborn as Blackrock itself.",
        "A Dark Iron {class} greets the dawn with a grin and a fistful of soot.",
      } },
      Vulpera = { epithet = "Vulpera", lines = {
        "A vulpera {class} wakes with ears up, sniffing out breakfast and trouble in that order.",
        "The vulpera {class} walks the caravan line checking packs, wheels and snacks.",
        "A {class} of the vulpera checks the bag of tricks twice. You never know.",
        "The vulpera {class} keeps watch from atop a crate, tail curled, eyes sharp.",
        "A vulpera {class} greets the dawn with a stretch, a yawn and a plan for the road.",
      } },
      Haranir = { epithet = "Haranir", lines = {
        "A haranir {class} wakes among the roots, listening to the forest stir.",
        "The haranir {class} walks the camp barefoot, feeling the soil for news.",
        "A {class} of the haranir checks the gear and the roots alike, both with care.",
        "The haranir {class} keeps watch beneath the great canopy, patient as an old tree.",
        "A haranir {class} greets the dawn with a hand pressed to the living earth.",
      } },
    },
  },
}
