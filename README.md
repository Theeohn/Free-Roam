# Free Roam

Walk, run, cycle and surf in any direction on the normal overhead map, instead
of one tile at a time, and (new in 1.0.0) **fly**: ride the Pokémon you choose
for FLY over the overworld, off the grid, and land wherever you could walk.
Works on **Gen 1, Gen 2 and Gen 3**, all 11 games, on **HeartGold and
SoulSilver**, and (new in 1.9.91) on **Black and White**: one mod for all fifteen. The camera and view are
unchanged, just no longer locked to the grid.

- **Keys / d-pad:** eight directions. Hold two together for a true 45° diagonal.
- **Left stick:** a full 360°.
- **Phone touch d-pad:** eight directions or a full 360° (see `TOUCHPAD`).
- **Constant speed:** the stick sets the direction, not the speed.
- **Bike and running shoes:** work at their usual speed (Surf has a speed of its own, below), and so do other
  mods that change walking speed.
- **Your follower Pokémon walks free too:** it follows the exact path you
  walked, at your speed, about 1.4 tiles behind, in any direction and around any
  curve: Yellow's Pikachu, and the companions of Vivid Worlds OG, Wilds of
  Hoenn (Vivid Worlds), Untamed Tohjo and Untamed Advanced, with GBC, HG/SS
  or PMD art.
- **Flight (ON to start):** FLY from the party menu asks **FLIGHT** or
  **MAP**. FLIGHT lifts you onto that Pokémon's back and you fly anywhere, a
  full 360° on a stick and true 45° diagonals on the d-pad, keys and WASD;
  MAP is the game's own FLY. See [Flight](#flight).
- **Surf ride (ON to start):** surfing, the Pokémon you surf on is drawn
  under you, part of it in the water, you sitting on its back. See
  [Surf ride](#surf-ride).

## Pairs best with

Free Roam needs none of these. Each one it finds, it works with:

- **[Recomp Achievements](https://github.com/ElvieBlooms/recomp_achievements)**
  gives Free Roam its own **FREE ROAM** tab of achievements, for roofs,
  flight, surfing and riding (see [Achievements](#achievements)).
- The follower mods put a Pokémon behind you. Free Roam walks it off the
  grid with you, and its talk gains **Ride** (and **Fly**, when it can use
  FLY) so you can ride it (see [Riding](#riding)). Their art also draws the
  Pokémon you fly and surf on.
  - **[Vivid Worlds OG](https://github.com/poooooby/vivid-worlds-og)**
    (Gen 1 / 2): Ride and Fly join its own follower menu.
  - **[Vivid Worlds](https://github.com/poooooby/wilds-of-hoenn)** (Gen 3):
    Ride and Fly join its own follower menu, and its true-to-size HG/SS art
    is what you ride, fly and surf on.
  - **[Untamed Tohjo](https://github.com/goldenroddeptstore/untamed-tohjo)**
    (Gen 1 / 2): a Fly / Ride menu follows its own talk.
  - **[Untamed Advanced](https://github.com/goldenroddeptstore/Untamed-Advanced)**
    (Gen 3): a Fly / Ride menu follows its own talk.

- **[Papermon](https://github.com/Nexhas28/papermon)** (FireRed /
  LeafGreen and Crystal in 3D): flights, roofs, clifftops and rocks stand at
  their real height in its field (see [Papermon](#papermon)).
- **[Kanto Gear](https://github.com/AverageConsumer/kanto-gear)**: a
  **Flight** app in its Silph Store, to take off and land with one touch (see
  [Kanto Gear](#kanto-gear)).

Also from Wooble:

- **[WoobleDex](https://github.com/poooooby/national_dex_gen3)** (the
  National Dex mod): every generation's Pokémon to catch, so the
  riding achievements' newer species, like Bouffalant and Mudsdale, can
  be found. Free Roam's size checks come from its Pokédex
  heights.
- **[WoobleSpritePack](https://github.com/poooooby/g9-battle-sprites-gen3)**
  (battle sprites): modern battle sprites for every species.
- **[WoobleView](https://github.com/poooooby/gen3-hd-sprites)** (HD
  sprites): true-to-size HD battles.
- **[WoobleSpawns](https://github.com/poooooby/g1r_modern_spawns)** (modern
  spawns): modern encounter tables, so Pokémon from every generation turn
  up in the wild to ride, fly and surf on.

## Install

**Easiest:** in the game's launcher, use **Import mod .zip** (or just drag
`Free-Roam-1.9.99.zip` onto the game window). Works the same on Windows, Mac
and Linux.

**Manually:** unzip `Free-Roam-1.9.99.zip` into a `Free-Roam` folder inside the
game's `mods` folder:

| OS | Mods folder |
| --- | --- |
| Windows | `%APPDATA%\LOVE\pokemon-love2d\mods\Free-Roam` |
| macOS | `~/Library/Application Support/LOVE/pokemon-love2d/mods/Free-Roam` |
| Linux | `~/.local/share/love/pokemon-love2d/mods/Free-Roam` |

(Portable installs keep `mods` in the game's own folder instead.)

**Nothing else is needed.** Every other mod named in this README (Vivid
Worlds OG, Wilds of Hoenn, Untamed Tohjo, Untamed Advanced, Emerald Lens,
QoL Comp, GameShark and the sprite and dex mods) is optional: Free Roam
works with them when they're installed and works fully on its own when they
aren't.

Either way, finish by enabling **Free Roam** in the Mod Manager (`F10`) or a
profile.

Supports Red/Blue/Yellow, Gold/Silver/Crystal,
Ruby/Sapphire/Emerald/FireRed/LeafGreen, HeartGold/SoulSilver and Black/White. It needs a
version of the recomp with mod API 3.

## Options

In the Mod Manager (`F10`) → **Free Roam** → **OPTIONS**.

| Option | Values | What it does |
| --- | --- | --- |
| `FREE ROAM` | ON / OFF | ON: you walk off the grid, in any direction, and so does the Pokémon following you. OFF: you're both back on the grid, tile by tile, on the next frame, without restarting. |
| `STICK 360` | ON / OFF | ON: the left stick moves you in any direction. OFF: the stick acts like a d-pad (eight directions, or four with KEY DIAGONALS off). |
| `KEY DIAGONALS` | ON / OFF | ON: holding two directions on the keys or d-pad walks a true diagonal. OFF: keys and d-pad go four ways only, but you still move freely between tiles rather than snapping to the grid. |
| `TOUCHPAD` | DEFAULT / DIAGONAL / 360 | The on-screen d-pad on phones and tablets. DEFAULT: the game's own four directions. DIAGONAL: your thumb's angle picks one of eight directions. 360: you walk exactly where your thumb points, like a stick. Speed never depends on how far you push. |
| `TRUE PACE` | OFF / ON | ON: walking and running are slower than the game's own pace (a tile takes 24 frames walking instead of 16, and 11 running instead of 8). Flying, surfing and riding a Pokémon slow down by as much as a run does (7, 6.3 and 5.3 tiles a second become 5.1, 4.6 and 3.9). The bicycle keeps its speed. |
| `FLIGHT` | ON / OFF | ON: FLY from the party menu asks FLIGHT (fly freely over the overworld, see [Flight](#flight)) or MAP (the game's own FLY). OFF: FLY is the game's own town map, as always, and none of Flight's features run. |
| `SURF RIDE` | ON / OFF | ON: while surfing, the Pokémon you surf on is drawn under you (see [Surf ride](#surf-ride)). OFF: the game's own surf sprite, as always. |
| `TRUE SPECIES` | ON / OFF | ON: a Pokémon too small to carry you can't: under 3'00" it can't be ridden, under 2'06" it can't take you up in FLIGHT, under 2'00" it isn't drawn under you on the water (see [Who can carry you](#who-can-carry-you)). The game's own FLY to a town and its own SURF never ask for a size. OFF: any size carries you. |
| `OPEN LAND` | ON / OFF | Red, Blue, Yellow, Gold, Silver, Crystal, FireRed, LeafGreen, HeartGold and SoulSilver. ON: the land between the routes is there (see [Open land](#open-land)). OFF: the maps are the game's own. It counts from the next start of the game. |

`FREE ROAM`, `STICK 360` and `KEY DIAGONALS` start ON; `TOUCHPAD` starts on
360; `TRUE PACE` starts OFF; `FLIGHT`,
`SURF RIDE`, `TRUE SPECIES` and `OPEN LAND` start ON. Menus and everything else still read the d-pad the normal way.

## How it works

The game still runs on its tile grid. The mod moves the player smoothly between
tiles and keeps track of which tile they're standing on, so the game's own rules
still handle everything tied to tiles: walls, grass, encounters, warps, ledges,
boulders, trainers, scripts and cutscenes. When you brush against a wall you
slide along it instead of stopping dead. Each generation has its own movement
code, so the mod hooks into the right one for the game you're playing.

Surfing works the same way: on the water you move freely, at 6.3 tiles a second in every game,
and touching dry land steps you off as usual.

### Followers

A follower Pokémon walks the path you really walked. The mod keeps a short
trail of where you have been and keeps the follower on it, about 1.4 tiles
of path behind you, and pressing A facing it reaches it there. When the trail gets longer, the follower moves along it by the
same amount, so it walks at your speed, through the same curves and never
through a wall. Turn back the way you came and the loop you made is cut out
of its path. It stops while you walk over it, then follows on the other side
without jumping. Stop on top of it and after a moment it steps round to your
back, one tile behind the way you are facing, so it never ends up standing in
front of you. If something blocks the spot behind you, it goes back along the
path you just walked instead. Across a map edge it carries on walking, with
no jump.

Follower sprites only have four directions. The mod picks the one closest to
the way the follower is really heading, sticks with it near a 45° tie, and
waits a few frames before turning, so it never flickers on a diagonal. Its
walk animation runs on the distance it covers, slows on diagonals the same
way yours does, and follows TRUE PACE. The follower mods don't need to know
about any of this:

- **Vivid Worlds OG and Wilds of Hoenn (HG/SS or PMD art):** the extra
  spacing these mods give a large sprite is pointed back along the way the
  follower is really walking, not just one of the four directions. Its length
  is the one the mod settles on for each direction, blended by the real
  heading and eased, so a big or long Pokémon (HD sprites' larger sizes
  included) glides round turns and settles smoothly when you stop, with no
  push and pull, at every pace (walk, run, TRUE PACE). PMD walk animations are
  slowed or sped up to match the follower's real speed.
- **Untamed Tohjo:** its own follower NPC is walked the same way. Its
  bobbing GBC idle animation is left as it is. In Yellow, with Pikachu out
  as well, it walks two tiles behind you, behind Pikachu, rather than on top
  of it.
- **Untamed Advanced:** its follower walks the trail, and its own walk and
  run animations face the way it is going. Coming out of its ball, going
  back in, talking and scripts are still that mod's own.

On screen the follower moves with you, so on a diagonal it stays exactly
the same distance from you instead of shaking by a pixel.

The follower is handed back to the game (put down on its tile) whenever the
game or its mod needs it: a cutscene or script that moves it, Yellow's Poké
Center hop and its story scenes, Untamed Advanced's ball and talk. It is
also handed back when `FREE ROAM` is OFF: you both walk on the grid again.

On diagonals the screen scrolls smoothly, the player sprite stays steady, and
the walk animation is slowed slightly so it matches the actual speed. Walking
from a town onto a route (or any other map edge) keeps you exactly where you
were walking, rather than putting you back on a tile line.

## Field moves

Always on (no option). A Pokémon in your party can use a field move it
doesn't know when:

- you hold the TM or HM that teaches it,
- it could learn that move (by that machine or by level), and
- the move would work right where you are, by the game's own check: SURF
  facing water, WATERFALL / WHIRLPOOL facing one, DIVE on a dive spot, CUT
  facing a cuttable tree, HEADBUTT facing a Headbutt tree, ROCK SMASH facing
  a breakable rock, STRENGTH facing a boulder, FLASH in an unlit cave, FLY /
  TELEPORT outdoors, DIG in a cave, SWEET SCENT where wild Pokémon live,
  SECRET POWER facing a base spot.

The move then shows in its party menu, with its field moves. You still need
the HM's badge. A move no TM/HM teaches (TELEPORT, SOFTBOILED, MILK DRINK)
works only for a Pokémon that knows it. The menu still holds eight rows
(CANCEL gives way first; B still backs out). TRUE SPECIES has no say here: a
Pokémon of any size FLYs you to a town and SURFs.

This is QoL Comp's FIELD MOVES, now part of Free Roam. If QoL Comp's toggle
is also on, Free Roam replaces its rows with its own, so a move is never
listed twice.

## Flight

Turn `FLIGHT` on, open the party menu, pick a Pokémon and choose **FLY**.
You're asked **FLIGHT** or **MAP**:

- **FLIGHT**: the Pokémon takes off with you on its back, and you fly freely
  over the overworld.
- **MAP**: the game's own FLY: the town map, then your Pokémon sweeps you
  away to the town you pick.
- **B**: back to the party menu. The question opens over the party menu on
  every game: on Red/Blue/Yellow in the engine's menu box, on
  Gold/Silver/Crystal in the party menu's own little menu (where you picked
  FLY), and on the GBA games in the party menu's own two-choice window.
  With **WoobOS**'s modern party menu, the question is asked inside its own
  window instead, as two yes / no questions: "Take off in free FLIGHT?"
  (YES: FLIGHT), then "Or fly to a town on the MAP?" (YES: MAP; NO or B
  again: back to the party). MAP then opens WoobOS's 3D map wherever
  WoobOS has a Fly map of its own (Gold/Silver/Crystal with its Pokégear
  option on, and the GBA games); on Red/Blue/Yellow WoobOS's own FLY uses
  the game's town map, and so does MAP.

**Controls**

| Input | In the air |
| --- | --- |
| Left stick | Fly in any direction, a full 360° (`STICK 360`) |
| D-pad / keys / WASD | Eight directions, true 45° diagonals (`KEY DIAGONALS` off: four) |
| Phone touch d-pad | As `TOUCHPAD` says: four, eight or any direction |
| **B** | Land, straight down (see below) |
| **A** (hold) | Fly faster |
| START | The menu, as on foot |

Speed is constant whatever way you fly: 7 tiles a second, a little under the bicycle's 7.5. (A held no longer speeds you up, as of 1.5.0.)

**Taking off.** The same checks as the game's own FLY, run by the game's own
code: the badge FLY needs in that game (for example the Thunder Badge on
Red/Blue/Yellow and FireRed/LeafGreen, the Storm Badge on
Gold/Silver/Crystal), and you must be outdoors. You get off your bicycle to
fly, and on Cycling Road you can take off at any time, even while its hill is
rolling you. Come down anywhere on it, or on Hoenn's Seaside Cycling Road, and
you're back on your bicycle, just as landing on water has you surfing. While
surfing you take off straight from the back of the Pokémon
you're surfing on. Underwater (diving) there's nowhere to take off from, so
FLY skips the question and goes straight to the map. Any Pokémon whose party menu shows
FLY can carry you, so a mod that adds FLY without the move, like **QoL
Comp**'s field moves, works too, and so does any Pokémon taught FLY that
could never learn it (a cheat's Mewtwo, say): it flies on its own art.

**In the air.** Water, trees, fences, roofs and walls are all below you, and
so are doors: flying over one never pulls you down off it.
Nothing on the ground reaches you: no wild battles, no trainers spotting you,
no doors or warps, no step events, and follower mods' wild Pokémon
(**Vivid Worlds OG**, **Wilds of Hoenn**, **Untamed Advanced**) can't start a
battle by touching you. Flying past a map's edge takes you onto the next
route or town, the same way walking does, and you can turn straight round
and fly back the moment you've crossed. Indoors and in caves you can't
take off at all.

**Landing.** Press **B** and you come straight down onto the tile below you,
if it's somewhere you could normally walk, or if it's a **roof** or a
**rock in the water** (see below), or **open water you could surf on**
(see below). Anywhere else (water with no one to surf, a wall, a tree, a
ledge, a door or other warp tile, a person, ice, a current, a whirlpool or a
waterfall) you don't land: you and your Pokémon dip down a little and rise
straight back up, to show you can't land there, and you keep flying. Press a direction while you're coming down to change your mind and
fly on. With **GameShark**'s WALL WALK cheat on, you can land anywhere on the
map.

What counts as walkable is read from each tile's own properties (its
collision and behaviour data, the same data the game walks by), not from any
list of places. So a mod that adds a new area, a new map or new tiles works
with Flight without needing anything extra.

**Landing on the water.** Over open water, if a Pokémon in your party can use
SURF (it knows the move, or a mod like **QoL Comp** lets it use SURF without
knowing it) and you have the badge SURF needs in that game, B lands you
straight onto the water already surfing: no "Want to SURF?" question, no hop,
and the surf music starts. With no one to surf, or without the badge, it's a
dip as before. Never onto a waterfall, a current or a whirlpool. Choose FLY
to take off from the water again.

#### Story-progress block

New in 1.9.9, in every game. A flight can't skip the story. Where the way isn't
open yet it is held in the air, and says "Story-progress block":

- at the edge of a map you couldn't walk or swim to yet;
- inside a map, at whoever or whatever blocks the road: Sudowoodo, Snorlax, a
  guard, a scene that waits for you;
- and B doesn't land you on ground you couldn't get to yet.

Free Roam has no list of these places. It looks where a walk or a swim could go
right now, so as soon as the story moves someone or plays a scene, the way is
open. Water, trees, rocks and waterfalls are open when a Pokémon in your party can
use the move and you have its Badge. Every town you can FLY to and every map
you've stood on stays open. Roofs, rocks, clifftops and ground nobody can ever walk
to are never blocked.

There is no switch for it: nothing of the story can be skipped by flying. A landing
sets no scene off either; one begins when you walk into it. Where a scene begins as
soon as you come to a map, the map is closed to a flight until you've walked in. And
what Free Roam can't make out counts as closed.

**Between Johto and Kanto.** The square of mountains between Route 28, Route 26,
Route 22 and the Indigo Plateau is clifftop you can fly over and land on, in Gold,
Silver, Crystal, HeartGold and SoulSilver (the games have nothing there). It opens
with Route 26: from then on you can land and walk all over the top. The edge to a
route the story hasn't opened yet holds you, on foot as in the air, and says
"Story-progress block".

**Roofs, rocks and clifftops.** You can land on top of a building, on a
rock wide and round enough to stand on, or on the flat top of a mountain or
mesa that you can't walk onto, and walk around up there:

- Only whole tiles count. A roof tile counts when the whole tile is roof,
  and a rock counts when it holds a rock you could stand on: the cluster of
  four small rocks on Crystal's Route 41, the big round boulders of Johto
  (Route 27's, Route 42's, Blackthorn's, on land or in the water: all four
  tiles of one), and the small round rocks of the GBA games, on land or in
  the water. A tile that's only partly roof or partly rock, such as a
  quarter of a rock in rough water, can't be landed on, and neither can the
  pointed boulders and sea rocks of Hoenn and Kanto (too pointy to stand
  on) or a cliff's rocky edge.
- Clifftops: the flat rock tops of mountains and mesas, like Route 9's rock
  pillars and the ranges along Routes 3 and 4 in Red / Blue / Yellow and
  FireRed / LeafGreen, Route 23's stone terraces, the tops of Hoenn's
  mountains, Mt. Ember's grey terraces and the flat-topped big rocks off
  Route 128 and Five and Six Island. Never a cliff's face or its slopes.
  Where a clifftop runs into the same top that can be walked on (much of
  Hoenn's mountains, Sootopolis' rim), you can walk straight on from one to
  the other. In Gold / Silver / Crystal the tops of mountains and mesas can
  already be walked on, so you just land there.
- Hoenn's sandy and bumpy slopes (Route 111's, the Safari Zone's, Jagged
  Pass') slide you down, so you can't land on them.
- Only roofs you could stand on: never a wall, a window, a sign, a fence, a
  balcony, a tower's eaves or a building's front. The Pokémon Center's and
  Mart's logo row is their front, not roof; the roof above it counts. Steep
  roofs (Sootopolis' cones, the domed contest halls, the Weather
  Institute's domes) don't count. A walled-off part of a roof, like the box
  on Lilycove's department store, doesn't count, but the open deck round it
  does. You can't step from one building's roof down onto another's, or
  onto a ledge below it.
- Up there you can only walk onto more of the same, so a roof's edges hold
  you in, and a rock is just its own tiles (a boulder's four). With
  GameShark's WALL WALK on you can walk off.
- **A** takes off again, on the Pokémon that brought you up there (1.9.9). Not
  on a clifftop: that is ground like any other. FLY from the party menu works everywhere, and MAP flies to a town.
- Nothing on the ground reaches you up there: no trainers, no wild battles,
  no talking to people below. Your follower comes back out beside you up
  there, just as it does after any landing, drawn over the roof with you,
  and you can talk to it there: its menu's Fly and Ride work from a roof.
- A route gate's roof counts too, even where the map's seam cuts the
  building in two (the gate just outside New Bark Town: its roof is on
  Route 46, its wall on Route 29).
- **Saving up there keeps you there** (1.9.9): on a roof, a rock, a clifftop, or the
  clifftop between Johto and Kanto. The game goes on in the very spot. Nothing looks for
  a safe place for a game without Free Roam any more (1.9.91): see "Before you take Free
  Roam out" under Things to know.

Where the roofs come from:

| Game | How roofs and rocks are found |
| --- | --- |
| Red / Blue / Yellow | Each tile's colour data: all four of its 8×8 pieces use the roof palette, so walls, windows and fences never count. The Pokémon League's roof on Indigo Plateau, drawn in the plateau's ground colours, is named on its own. These games have no rocks in their water. Clifftops are the mountains' own tiles: the overworld's mountain texture and rim, and the plateau's terrace tops and side posts (never the dark face below a terrace, and never a lone post's cap). |
| Gold / Silver / Crystal | Read from the art, as you'd see it: a building is its wall with its roof on top. The wall's tiles are learned at the doors (and at a gatehouse's side entrances, on a route with no door). Up each column, whatever sits on a wall and isn't wall is roof, a few rows deep at most. So a roof counts whatever its colour (the Ilex Forest gate south of Goldenrod is brown, Ecruteak's houses dark, Kanto's grey or red), and so do buildings without a door of their own. Walls, windows, signs, fences, rocks, a tower's face and the eaves down a tower's sides never count, and neither does the next building's wall above a roof. Tiles in grass or water colours are never a building. Any tile drawn wholly in the ROOF palette counts too. Rocks are the tiles whose collision byte marks the small rocks in the water, and the round boulders: a block whose 16 tiles draw one whole boulder, rim to rim (a cliff's rocky corner never makes the whole pattern). |
| Ruby / Sapphire / Emerald / FireRed / LeafGreen | These games don't mark roofs at all, so Free Roam carries a list of the roof tiles of every original town and route tileset, built from the games' disassemblies, with buildings' faces taken off: rows and columns of windows, and the face of a tall building or tower, are never on it. Fortree's lone palm trees, wide enough to stand on, are on it too. A tileset a mod brings that isn't on the list (a new building, a new area, a whole new region) is read from its art instead, the same way the lists were made: the 8×8 pieces of each tile are read from the game's tile atlas, the wall's pieces are learned beside each door, and whatever stands on a wall and isn't wall, a few rows deep, is roof (eaves, single-cell posts and terrain running past a building left off). Rocks are on a list too: the small round rocks that sit whole in one tile, on land or in the water, on all five games (the pointed boulders and sea rocks, rocks drawn across four tiles and the rocky edges of cliffs are left off), and so are clifftops: the flat rock tops of the mountains, mesas and big flat rocks that can't be walked on (never a face, slope or rim). |

On Gen 1 and Gen 2 this works on any map, a mod's new ones included. On the
GBA games it works on any map built from the original tilesets; with a mod's
own tileset, its roofs are read from its art once the tile atlas has loaded
(before that, from its shape); an odd building can still be missed, and you
just dip over it.

**Fast travel is always there.** Choose MAP at the question, or in the air
choose FLY again: the game's own town map opens, and picking a town flies
you there the usual way.

**Riding.** Your Pokémon flies under you, nearly two tiles above its shadow, with
you sitting on its back (a very tall Pokémon flies a little lower, so you
stay on screen). The shadow sits a little way up the tile you're
over (7 pixels above its bottom edge), right where your feet come down when
you land. The two of you bob together in time with its wings
(a beat every 10.5 frames), so you never shift against it. If the Pokémon's
art has **flying sprites**, it flies on them: a PMD sheet's own fly
animation (Wilds of Hoenn). The HG/SS and GBC "hovering" sheets are water
art, drawn cut off at the waterline, so a flight never uses them: the whole
Pokémon flies on its walk art instead. Otherwise it moves with the same walk animation its
follower mod walks it with: **Vivid Worlds OG** and **Wilds of Hoenn** (one
foot's frame, standing, the other foot's, standing; PMD its walk
animation), **Untamed Tohjo** (the game's own walk: the walk frame,
standing, the walk frame mirrored, standing) and **Untamed Advanced** (its
follower's own stand / walk animation). So a Crobat flaps its wings instead
of gliding. Which sprites a Pokémon has is read from what's installed (the
sheet the mod actually finds for it), not from a list of species, so a dex
mod's new Pokémon and other sprite packs work the same way.
A lot of
overworld art draws its second wing or walk frame with the body a pixel or
two lower; Free Roam measures that once per direction from the art itself
and keeps you seated on the body as it moves, so the art's own movement is
the bob. Art whose body holds still gets a one-pixel bob, you and the
Pokémon together. You are drawn by whatever draws
your player, so player-sprite mods like **Emerald Lens** (and Crystal Lens)
ride along. Its art comes from the first of these you have installed:

| Game | Art used for the Pokémon you ride |
| --- | --- |
| Ruby / Sapphire / Emerald / FireRed / LeafGreen | **Wilds of Hoenn** (HG/SS or PMD, in its own Sprite Style setting, with its rider seats), then **Untamed Advanced** |
| Red / Blue / Yellow / Gold / Silver / Crystal | **Vivid Worlds OG** (HG/SS or GBC, in its own Sprite Style setting), then **Untamed Tohjo** (GBC) |
| HeartGold / SoulSilver | the game's own walking Pokémon, all 493 with their forms and shiny colors (see [HeartGold and SoulSilver](#heartgold-and-soulsilver)) |
| Black / White | **Wilds of Hoenn**, as in HeartGold and SoulSilver (see [Black and White](#black-and-white)) |

**In the first eleven games a follower mod is needed** (1.4.0): without one of
these four, there's no riding, FLIGHT isn't offered (FLY is the game's own town
map) and surfing looks as it does in the game. Party icons no longer stand in.
HeartGold and SoulSilver need none. Black and White do: they have no walking Pokémon of their own.

So all three styles of overworld art, GBC, HG/SS and PMD, are covered. A Pokémon a dex mod adds flies with whichever of
the above has art for it. Every Pokémon flies as itself: where Wilds of
Hoenn's own Fly would swap in a Pidgeot (for a Pokémon it has no flying art
for, or one that can't normally learn FLY), Free Roam asks Wilds of Hoenn
for that Pokémon's own walk art instead, and if it has none the next mod on
the list draws it.

**Your follower** (Yellow's Pikachu or a follower mod's partner) waits out
the flight: it's hidden while you're in the air or on a roof or rock, and
appears beside you when you land on the ground. It stays hidden when you fly
from one map to the next too: the follower the next town or route makes for
you is never drawn, not even for a frame. This covers the game's own
followers and any follower mod that uses them (Vivid Worlds OG, Wilds of
Hoenn), plus Untamed Tohjo's and Untamed Advanced's own. On the surf ride,
if the Pokémon you're surfing on is the one following you, it's under you,
so the follower is hidden until you're back on land.

## Surf ride

With `SURF RIDE` on, while you surf the Pokémon you're surfing on is drawn
under you in place of the game's own surf sprite (Gen 1 / Gen 2) or surf
blob (Gen 3), with you sitting on its back, the same way you ride it in the
air:

- **Followers on the water:** a follower that knows or can learn SURF keeps
  following while you surf or dive; any other waits out of sight until you're
  ashore, as does the Pokémon you're surfing on. Untamed Advanced hides its
  follower on water itself.
- **In the water:** if its follower mod has **water sprites** for it (an
  HG/SS or GBC swimming sheet, else its hovering one; Wilds of Hoenn's PMD
  art cut at its own waterline), it uses them and sits on the water exactly
  as that mod's follower does when it swims beside you. Otherwise its walk
  sprite floats with the water line just under its **widest point**, read
  from the sprite's own pixels: a bottom-heavy Pokémon like Lapras keeps its
  shell above the water and only its flippers go under, while a slim
  upright one sits a little deeper, never more than 40% of its height.
- **Which Pokémon:** the one whose SURF you picked from the party menu; or,
  surfing by walking into the water, the one the game itself surfs with (its
  own SURF check, so QoL Comp and similar mods count); and when you land on
  the water from a flight, that same Pokémon: the one that can actually
  SURF, never a party lead that can't (unless a mod gives it SURF).
- **Its art and animation** come from exactly the same mods as a flight
  (Wilds of Hoenn, Untamed Advanced, Vivid Worlds OG, Untamed Tohjo; dex
  mods and WoobleView carry through), walking its follower mod's own walk animation, and bobbing with
  you on it.
- **You** are drawn on foot and standing on its back on every game, as
  your player-sprite mod dresses you: Emerald Lens's (or Crystal Lens's)
  own look rides, not its surfing sheet, whichever order the mods load in.
  On Red/Blue/Yellow and Gold/Silver/Crystal that's the game's normal
  player sprite with its own palette; on the GBA games, the on-foot avatar
  the game (or the mod) picks.
- Hopping on or off the water, diving and fishing keep the game's own
  sprites. If the art can't be drawn, the game's own surf sprite is used.
- **Emerald Lens's own ridden Pokémon:** if Emerald Lens's SURF option is
  set to one of its ridden Pokémon for the game you're playing, Emerald Lens
  draws the surfing player and the surf ride stands aside for it. With its
  SURF option OFF (the default: the look's own surf blob, or the game's),
  the surf ride draws.
- Turn `SURF RIDE` off and surfing looks exactly as it does in the game.

**No saving in the air.** While you're flying, choosing SAVE from the START
menu just says **"Land first to save the game!"**, and any other save (a
mod's autosave, say) is refused until you land. Land on the ground, or on a
roof or rock, and SAVE works again.

### Kanto Gear

New in 1.6.0. With **Kanto Gear** installed, its Silph Store has a **Flight**
app, with a feather for its icon. Add it, and put it on your home screen:

- **On the ground**, a touch takes off at once: no menu, and no FLIGHT or MAP
  question. The first Pokémon in your party that can fly you carries you. It
  works from a roof, a rock, a clifftop, the water and your follower's back
  too.
- **In the air**, a touch is **B**: you land where B would land you, and dip
  where it wouldn't.
- The checks are FLY's own (the badge, outdoors, the size). If you can't fly,
  the game says why. If nobody in your party can carry you, it says so.
- A touch while a menu, a message or a battle is up does nothing.

The app speaks whatever language Kanto Gear is set to (とぶ in Japanese,
Fliegen, Volar, Vol, Volo, Voar).

It's offered while `FLIGHT` is on and a follower mod that can carry you is
installed (Vivid Worlds OG or Untamed Tohjo on Gen 1 / 2, Wilds of Hoenn or
Untamed Advanced on Gen 3; HeartGold and SoulSilver need none). Kanto Gear looks when a game is loaded, so after
turning `FLIGHT` back on, load your save again if the app isn't there.

### Papermon

New in 1.6.0, and in 1.6.1 for Crystal. **Papermon** draws FireRed, LeafGreen
and (from its 1.13.0) Crystal in 3D. In its 3D, Original and HGSS views:

- **You stand on what you land on**: roofs, clifftops and rocks, at their
  real height. On a sloped roof you walk up and down the slope. Your follower
  stands up there beside you.
- **You fly over what's in the way.** You climb over a tall building, a tree
  or a cliff as you come to it, settle again behind it, and come down onto the
  roof. The camera goes up with you, and the round shadow lies on whatever
  is below you: that's where you'd land.
- **The Pokémon you ride is drawn**, in the air, on the water and on the
  ground, in every art style, at its WoobleView Species Size.
- **Every roof is the one you see.** Papermon's roofs come further south than
  the flat map draws them, over what are walls there. All of a roof can be
  landed on and walked, from its front edge to its back, and nothing behind it
  can. That goes for every building the flat view lets you onto, and for a few
  more (Pokémon Tower, the Pokémon Mansion). Change the view with F7 while
  you're up on one and you stay on the building.

- **What's under a roof stays under it** (1.6.2, every game). A roof can lie
  over the building's own door, a cave mouth, a warp mat or a moving tile: up
  there they do nothing to you.
- **Clifftops hold you up** (1.6.3). Ground the game never lets you walk to is
  raised in 3D, and people on it were drawn down at the level of the paths,
  sunk to their caps. You and your follower stand on top now, and stay up: the
  edge is an edge, and so is the edge of the map. Take off to leave.
- **Doors and caves are entered from the front** (1.6.3, every game, with or
  without Papermon). From the roof or the clifftop over one there is no way in.

Nothing needs setting up. The heights are measured from Papermon's own 3D
field as it's drawn, so they follow whatever version of Papermon you have.
With Papermon off (F7) or not installed, nothing changes: Free Roam doesn't
need it. On FireRed and LeafGreen the line isn't drawn in 3D while you fish
from the air; on Crystal it falls to the water below you.

On Crystal the flat view keeps its own rules (below), and the 3D view adds the
roofs only it shows: the Radio Tower's shorter right section, for one.

**For mod authors.** `exports.flight.quick()` (1.6.0) is the Flight app's
press: it takes off on the first Pokémon that can carry the player, or lands
one already flying, and returns true when the press was taken.
`exports.flight` has `airborne()`, `phase()`,
`mount()` (species, art source and style), `altitude()`, `perch()`
(`"roof"`, `"rock"` or nil) and, new in 1.5.0, `castOrigin()` -- while the
player casts a line from the air: the rod tip's world x, y (the space of the
player's px / py) and how many px the rider is above the ground, else nil (a
fishing mod that throws its own lure, Angler's Cove's, can throw it from
there instead of from the shadow; with Angler's Cove loaded Free Roam draws
only the rod in the air) -- and
`exports.isFlying()` answers the same question under Free Fly's name. The
events `mod.Free-Roam.flight_takeoff { species, level, art }` and
`mod.Free-Roam.flight_landed { reason, x, y, species, perch }` mark each
flight, and `mod.Free-Roam.flight_perch_left { reason }` the end of a stay
on a roof or rock;
`reason` is `landed`, `perched`, `fly` (the game's own Fly took over),
`warp`, `failed`, or the engine event that ended it.

## HeartGold and SoulSilver

New in 1.9.9. Everything above and below works there too, with nothing else
installed: the Pokémon that walks behind you is the one you ride, and any
Pokémon in your party has its walking picture in the game.

- **Where you sit**: on the back, never on the head, whichever way you go. Behind the
  head or the neck, before or between the wings, on the shell of Lapras and the turtles.
  Only what has no head up there carries you on its very top: balls, a mushroom, a
  whale, Metagross. Which kind of body a Pokémon has follows Wilds of Hoenn's species
  list. The same sprites are sat on the same way in the other eleven games (Wilds of
  Hoenn's and Vivid Worlds OG's HG/SS style).
- **[Kanto Gear](#kanto-gear)** 5.1.1 and up runs there (its support is a beta): the
  Flight app works as in the other games.
- **Wooble's mods for HeartGold and SoulSilver** work with it, none of them needed.
  Checked together with Free Roam in the real games: Wilds of Hoenn 2.5.0, WoobOS
  2.0.2, WoobleDex 2.0.1, WoobleSpawns 1.0.0, WoobleView 1.0.1 and the g9 battle
  sprites 1.14.0.
  - The partner **Wilds of Hoenn** walks behind you goes off the grid with you, its
    legs moving at your pace. Its talk menu gains **Ride** (and **Fly**) at the top,
    on a roof as well.
  - You ride, fly and surf on Wilds of Hoenn's own art, in its `Sprite Style`
    (HG/SS or PMD) and at the size its Species Sizes gives the partner. PMD art is
    sat on by the same seats as in the GBA games. A Pokémon it has no picture of is
    drawn with the game's own.
  - Its wild Pokémon can't start a battle with you in the air or up on a roof.
  - While another mod has a message or a screen up, you stand still under it.
- **What you can land on.** Every roof you could stand on, 50 degrees or less, right up to
  its edges. Flat rock the game walls off, the very point of a boulder or a sea rock,
  wave-breakers, the Magnet Train's track, the pit on Cinnabar Island. A fountain is
  waded in. Of anything that isn't a building only its own flat top counts, never the
  pillars that hold it up. Treetops, **hedges** (out since 1.9.91), signs and window sills
  are only flown over.
- **Achievements** (1.9.91): 28 of them, with Recomp Achievements 3.0.0. What you did
  before doesn't count (see [Achievements](#achievements)).

### Open land

![Johto and Kanto in HeartGold and SoulSilver, the whole map](docs/maps/heartgold-soulsilver-johto-kanto.png)

New in 1.9.91. The parts of the outdoor map that no town or route uses used to be empty, or filler
trees, water and rock. Now they're country, on the game's own kinds of tile, and the same idea is in
[FireRed and LeafGreen](#firered-and-leafgreen-open-kanto-and-the-sevii-islands) and in
[Gold, Silver and Crystal](#gold-silver-and-crystal-open-johto-and-kanto), and
[Red, Blue and Yellow](#red-blue-and-yellow-open-kanto).

- **Mountains, woods, meadows, sandy valleys and lakes.** Mt. Moon stands high over Routes 3
  and 4, there are two small snowy ranges by Mt. Silver, and maples about Ecruteak.
- **Coasts and islands**, with beaches and rocks in the shallows. Kanto's east is the open ocean.
- **Trails** from clearing to clearing and down to the beaches: some sandy, some only a lane of grass
  through the woods, some bare stone. (Many more since 1.9.99, in every region.) Flowers grow along them
  and on the meadows.
- **The Magnet Train's track** runs the whole way from Goldenrod to Saffron, on pillars. Land on
  it and walk along it. Its side walls hold you.
- **The harbor of Vermilion is open**: the ship has a way out to sea, under Cycling Road. Routes 11, 13
  and 14 keep the woods beside them.
- **It's ground like any other.** Walk, run, surf, land on it and take off from it.
- **Its tall grass and its water have the wild Pokémon of the route it lies by**, also with
  mods that change them. In the snow there are Ice types among them.
- **Trees, cliffs and fences are as solid as ever.** No way was cut into a route's own tree line:
  mostly you fly in, or come by sea.
- **A bank of fog is the end of the map**, two tiles deep all round. It never clears. (It is the
  fog of my other mod, [Hazy Memory](https://github.com/Theeohn/Hazy-Memory), which isn't
  needed for it.)
- **The Story-progress block** opens a piece of it with the route it belongs to. It's always on.
- **Save anywhere out there** and you go on in that very spot. That land is only there with
  Free Roam, so save somewhere ordinary before you take it out.
- `OPEN LAND` turns it all off, from the next start of the game on.

## FireRed and LeafGreen: open Kanto and the Sevii Islands

![Kanto and the Sevii Islands in FireRed and LeafGreen, the whole map](docs/maps/firered-leafgreen-kanto.png)

New in 1.9.91. All of Kanto lies in one open country now, laid out as in HeartGold and SoulSilver, with
the **Sevii Islands at their true size in the sea south of Cinnabar Island**. Fly or surf from Pallet
Town to Seven Island without a ferry and without a fade.

- **Kanto**: the mountains before Johto in the west (nobody gets over those), Mt. Moon's peak, the
  woods, the meadows, the bay of Vermilion with its way out for the ship, the ocean coast in the east.
  Stone steps lead up the terraces here and there.
- **Mt. Ember is a whole volcano**, all the way round to the sea at its back.
- **The Safari Zone is there as open land as well**, north of Fuchsia City: all four areas, with
  wild Pokémon that you meet and catch like any others. Go in by the gate and pay, and it's the
  game's own Safari Game, with its steps, its balls and its own Pokémon. There is no FLIGHT while that lasts.
- **Wild Pokémon**: those of the route or island it lies by. With **WoobleSpawns** each area gets a list
  of its own, by what kind of country it is (Rock types about Mt. Moon, Bug and Grass types in
  the woods), from the **National Dex** if you have that too. **Wilds of Hoenn** shows them
  walking about, as on any route.
- The fog at the edge, the Story-progress block, saving and the `OPEN LAND` option work as in HeartGold and
  SoulSilver, above.
- In Papermon's 3D the new land is there too, but the fog at the edge isn't drawn.

## Gold, Silver and Crystal: open Johto and Kanto

![Johto and Kanto in Gold, Silver and Crystal, the whole map](docs/maps/gold-silver-crystal-johto-kanto.png)

New in 1.9.91. Johto and Kanto are one open country here too: the Johto of HeartGold and SoulSilver above and
the Kanto of FireRed and LeafGreen, town by town at the size these games have them, out of the game's own
pieces and colors. There are no Sevii Islands. Fly in a straight line from Cianwood City to Lavender Town.

- **Johto**: the mountains and sandy valleys of the north, the two snowy ranges, the maples about Ecruteak
  City, the woods, meadows and coasts. It ends close behind Cianwood City in the west.
- **Kanto**: Mt. Moon's terraces over Routes 3 and 4, the woods, the bay of Vermilion with its way out to
  sea under Cycling Road, the ocean coast in the east. The islets lie where FireRed and LeafGreen have them.
- **The Safari Zone, as open land**, north and east of Fuchsia City: its four areas, smaller, with the wild
  Pokémon Kanto's Safari Zone used to have (Exeggcute, Rhyhorn, Tauros, Scyther, Chansey and the rest). The
  Warden is still away, so there is no Safari Game here.
- **The Magnet Train's track** from Goldenrod to Saffron: the rails Goldenrod City has go on out of the city,
  the same rails and fences all the way, to the back of Saffron City's station. Come down on it and walk
  along it, on the city's own rails too. Its fences hold you, and nobody gets on it from the street. It goes
  underground where it meets a route: walk or ride up to the rock, the screen goes dark, and you are on its
  other side. In the air you just fly over.
- **Wild Pokémon**: those of the route it lies by, by morning, day and night. In the snow about half are
  Swinub, Delibird, Sneasel, Jynx and Piloswine. With **WoobleSpawns** each area gets a list of its own, by
  what kind of country it is, from the **National Dex** if you have that too.
- The fog at the edge, the Story-progress block, saving and the `OPEN LAND` option work as above.
- In Papermon's 3D the fog at the edge isn't drawn.

## Red, Blue and Yellow: open Kanto

![Kanto in Red, Blue and Yellow, the whole map](docs/maps/red-blue-yellow-kanto.png)

New in 1.9.91. Kanto is one open country here too: the one of FireRed and LeafGreen above, town by town at the
size these games have it, out of the overworld's own tiles, in the game's own colors whichever `COLORS` you
play in. There are no Sevii Islands, and no Magnet Train yet.

- **The land**: Mt. Moon's terraces over Routes 3 and 4, the mountains of Johto's border in the west, sandy
  valleys, the woods, the bay of Vermilion with its way out to sea under Cycling Road, the ocean coast in the
  east, and the islets where FireRed and LeafGreen have them. The mountains can be walked on.
- **The Safari Zone, as open land** north of Fuchsia City: its four areas with the wild Pokémon your version has
  in them, as ordinary wild Pokémon. The Safari Game behind the gate is the game's own, and there is no FLIGHT in it.
- **Wild Pokémon**: those of the nearest route that has any, in the grass, on the water and by rod, so they are
  your version's own. With **WoobleSpawns** each area gets a list of its own, by what kind of country it is,
  from the **National Dex** if you have that too.
- The fog at the edge (dotted, in four shades, where the colors have no more), the Story-progress block, saving
  and the `OPEN LAND` option work as above.

## Black and White

![Unova in Black and White, the whole map](docs/maps/black-white-unova.png)

New in 1.9.91. Everything above works in Unova: walking, cycling, surfing and flying in
any direction, FLIGHT or MAP, the Story-progress block, landing and walking on roofs,
riding, field moves from the TMs and HMs in the Bag, and every option.

- **The Pokémon you ride** comes from **Wilds of Hoenn** (HG/SS or PMD, at its Species
  Sizes): Black and White have no walking Pokémon. Without it there is no FLIGHT and no
  riding, and everything else still works.
- **Unova has no empty middle any more.** The game has nothing between its ring of towns and
  routes. There are woods, meadows, lakes, desert heights in the middle, a range of mountains
  in the north with patches of snow, beaches and islets now, built out of the game's own grass,
  trees, cliffs and water, with boulders, tufts of grass and rocks in the sea here and there. Fly straight across,
  or come down and walk. Woods and high cliffs hold you. A low ledge you step up or down:
  walk against it.
- **Trails** (1.9.99): sandy ones, stony ones, and lanes of grass with stepping stones, from
  clearing to clearing and down to the shore, with flowers beside them.
- **Wild Pokémon live there** (1.9.99), in the tall grass, in the deep sand and snow and on the
  water: those of the nearest route that has any, in its season. The desert has the Desert
  Resort's, and the snow has those of a nearby winter route. The game itself rolls for
  them, so a Repel works and mods that change a route's wild Pokémon change these too
  (**WoobleSpawns** does, with the **National Dex** if you have it). With **Wilds of Hoenn** you
  see them walking and swimming about there too.
- **The end of the map is a bank of fog** (1.9.99), as in the other regions.
- **The Story-progress block** opens a piece of it with the route it lies by (1.9.99). It's always on.
- **Its lakes and sea can be surfed on**, if someone in your party can use Surf. Come down
  on the water from a flight, or stand at a bank, face the water and press **A**. Steer into
  a bank to go ashore (one no taller than a bank: a high cliff is flown up, not climbed).
  Where the new land touches a town's or route's own open
  ground, you walk straight from one onto the other. The game doesn't know the new water is
  there: save on dry ground before you take Free Roam out.
- **Places with a map of their own are seen from outside, where they belong**: Castelia's
  skyline, the bridges, Pinwheel Forest, the Dreamyard, Nimbasa's amusement park, the
  desert and others. You fly into them without a gate and without a fade.
- **Castelia City** has roofs to land on, and a second row of towers behind them. The
  streets are seen as in the game, and the view turns with them as it always did.
- **What you can land on**: roofs of 50 degrees or less, clifftops, rock islands, points of
  boulders and sea rocks, trucks, ships, planes, the Ferris Wheel's platform, parasols, the
  arches and pipes of the bridges, the beam across Skyarrow Bridge's towers. A fountain is
  waded in. A pillar with something on it can't be landed on, one with nothing on top can.
  Treetops, hedges, window sills and fences are only flown over.
- **The Entralink and the Entree Forest**: take off, fly, land and ride there. The water
  about the Entralink, a wall to the game, can be surfed on. The game's own FLY to a town
  stays shut there. Before you remove Free Roam, don't leave a save out on that water:
  to the game alone you'd be standing in a wall.
- **Not open from the start**: Liberty Garden, Unity Tower and Anville Town are flown to only
  once you've been there the game's way.
- **Your partner** is Wilds of Hoenn's. It walks off the grid with you, and its talk menu gains
  Ride and Fly. A mod is needed for a partner, as the games have none.
- **Achievements**: 28 of them, six of Unova's own (see [Achievements](#achievements)).

## Riding

New in 1.2.1. In HeartGold and SoulSilver, press **A** on your partner: after its
talk you're asked, as below (with Wilds of Hoenn there, in its own menu). In the other games, with a follower mod installed (Vivid Worlds OG, Wilds of
Hoenn, Untamed Tohjo, Untamed Advanced, or another that puts a Pokémon
behind you), you can ride the Pokémon that follows you. None of them is
needed: Free Roam finds each by its public exports and adds to what it
already does. Without one, nothing changes.

Face your follower and press **A**, as you always would:

- **Vivid Worlds OG** (Gen 1 / 2) and **Wilds of Hoenn** (Gen 3, HeartGold,
  SoulSilver): their own
  follower menu (Interact / Role / Recall / Cancel) gains **Ride** at its
  top, and **Fly** above that when the Pokémon can use FLY.
- **Untamed Advanced**, **Untamed Tohjo**, and any other follower mod: after
  the mod's own talk, a small menu asks **Fly / Ride / Cancel** (only the
  rows that apply).

**Ride** puts you on its back. You walk as you always do, with the grid's
rules (walls, grass, ledges, encounters, trainers), at **5.3 tiles a second**
(a walk is 3.75), with or without the running shoes. The Pokémon is drawn under you,
walking its own walk, with you seated on its back, so Emerald Lens and
other player-sprite mods ride along. Where you sit is read from that
Pokémon's own art (HG/SS, PMD, GBC or GBA), as it's drawn,
with WoobleView's sizes (Species Sizes) and HD drawing included: it's
measured exactly as it's drawn on screen. You're always drawn whole, never
cut off at the waist, and tall grass isn't laid over you. Your feet always
touch it, on every frame of its walk: just on its back, the rest of you above
them, however small or low in the water it is. Seen from the side, you sit on
the back, not the head, a wing or a thin vine or tail sticking up from
it, and facing right mirrors facing left exactly. On one that stands upright
(Dragapult, Golurk, Beartic) you hang on its upper back, side on as from
behind. On Lapras and the turtles
(Squirtle's line, Torkoal, Turtwig's line, Tirtouga, Carracosta,
Turtonator, Chewtle, Drednaw) you ride on the shell every way you go. Since 1.9.91 you're
clear of the neck as well: on Lapras, and on some 300 others with the PMD sprites and 70 with the
HG/SS ones, you moved back off the neck onto the back or the shell, whatever the size they're
drawn at. A few
PMD shapes have a hand-placed seat (Black Kyurem, Giratina, Torterra in
front of its tree). Walking up or down, you sit on its middle (the line its body is
mirrored about), even where its art stands off its tile's centre. With the
HG/SS and PMD styles (Wilds of Hoenn, and Vivid Worlds OG's HG/SS), walking
down puts its head in front of your lower half and leaves your face clear,
and walking up shows its tail behind you and its head beyond you. With GBC
art and the Untamed mods you're drawn straight on top, your feet just on its
top. You stay
on its body through every step of its walk: on HG/SS, GBC and GBA art the
seat fits the body all its walk frames share, and on PMD art, which animates
itself, you move with its body frame by frame. You're seated as you're
drawn: your sprite's own height, hips and feet are read off the art the game
really draws for you, on every game, so Emerald Lens's looks (Game Boy or
NDS-sized), any other player-sprite mod's, or the game's own all sit right.
While you
ride, the follower is out of sight because it's under you. **B** while
standing still gets you off, and the follower steps back in beside you. The
bicycle, Surf, taking off, the game's own FLY, a blackout or a loaded game
also gets you off.

**Fly** takes off in FLIGHT on that Pokémon straight away, after the
game's own checks (its badge, outdoors). It appears only outdoors, with
FLIGHT on, and only for a Pokémon that could carry you from the party menu
(below).

### Where you can ride

Outdoors and in the wilderness (caves, forests, tunnels) you ride freely,
through cave mouths and back out. Most buildings are off-limits: going
through a building's door gets you off, and Ride isn't offered inside.
**Pokémon-friendly buildings** are the exception. You can ride in through
their doors, around inside and back out, though never fly:

- Pokémon Centers, Poké Marts and the department stores (Celadon,
  Goldenrod, Lilycove), every floor, elevator and roof
- route gatehouses, Day Cares, Moomoo Farm's barn (not the farmhouse),
  Olivine Lighthouse and the Power Plant
- the Pokémon Leagues: Indigo Plateau, the Elite Four's rooms, the
  Champion's room, the Hall of Fame, and Ever Grande's League building
- Gyms and the Fighting Dojo
- battle facilities and link rooms: the Battle Tower, the Battle Frontier
  and Battle Tents, the Trainer Tower, Trainer Hill, the Trainer House, the
  Trade Center, Colosseum, Union Room and Record Corner
- Pokémon Fan Clubs, the Safari Zone's houses and office, the contest
  halls, the Pokémon labs (Oak's, Elm's, Birch's, Cinnabar's), the Pokémon
  schools, Pokémon Tower, the Pokémon Mansion, the volunteer Pokémon house
  and the Dragon Shrine
- the Underground Paths, Goldenrod Underground, the port passages, and the
  villains' hideouts
- Sprout Tower, Tin Tower, Burned Tower, the Ruins of Alph, Mt. Pyre, and
  Secret Bases

Homes, shops other than Marts, offices (Silph Co., Devon Corp., the Radio
Tower), Game Corners, museums, the Trick House, ships (the S.S. Anne, the
Fast Ship, the S.S. Tidal), harbors and stations are not. Free Roam reads
whether a map is outdoors, a cave or a building from the game itself (Gen 1:
its tileset; Gen 2: its environment; Gen 3: its map type), and tells a
friendly building by its name, so a mod's new building named like these
counts too.

### Who can carry you

FLIGHT follows the party menu's own FLY rules, from the follower's menu or
the party menu alike. A Pokémon can carry you if it **knows FLY**, or if the
game grants it FLY without the move (a mod that lets HMs be used without
teaching them, through the engine's `fieldmove.eligibility`) **and its
species can learn FLY**. So a mod like that never puts a Rattata in the sky.
The badge and the outdoors check run at takeoff, as on the party menu.

With **TRUE SPECIES** on (the default), a Pokémon also has to be big enough, by its Pokédex height: 3'00" to ride,
2'06" for FLIGHT, 2'00" to be drawn under you on the water. With it off, any Pokémon carries you.

<details>
<summary><b>Species sizes: every Pokémon too small to ride, fly or surf on (click to open)</b></summary>

*The same as a document of its own: [docs/species/species-sizes.md](docs/species/species-sizes.md).*

With **TRUE SPECIES** on (the default), size counts too, by the Pokédex
height:

| | at least | too small |
|---|---|---|
| **Ride** (on foot) | 3'00" | Ride isn't offered |
| **FLIGHT** | 2'06" | FLY goes straight to the town map, without asking FLIGHT or MAP |
| **Surf ride** | 2'00" | you surf as the game draws it |

Only these three ask for a size (1.9.9). The game's own FLY to a town and its own
SURF work with a Pokémon of any size, as they do without Free Roam.

With TRUE SPECIES off, any Pokémon carries you, whatever its size.

The height comes from the game's own Pokédex entry first (so a Pokédex or
species mod's numbers count), then from the national Pokédex heights built
into Free Roam for all 1,034 species, Generations I to X. It's compared as
the Pokédex prints it, to the inch (0.6 m is 2'00", 0.9 m is 2'11"). A
made-up species with no Pokédex number and no height counts as big enough
for everything. The follower art mods only scale their art and record no
real heights, so the Pokédex heights are what counts.

<details>
<summary><b>Can't be ridden (under 3'00"): 485 species</b></summary>

**Generation I (58):** Bulbasaur 2'04", Charmander 2'00", Squirtle 1'08", Caterpie 1'00", Metapod 2'04", Weedle 1'00", Kakuna 2'00", Pidgey 1'00", Rattata 1'00", Raticate 2'04", Spearow 1'00", Pikachu 1'04", Raichu 2'07", Sandshrew 2'00", Nidoran♀ 1'04", Nidorina 2'07", Nidoran♂ 1'08", Nidorino 2'11", Clefairy 2'00", Vulpix 2'00", Jigglypuff 1'08", Zubat 2'07", Oddish 1'08", Gloom 2'07", Paras 1'00", Diglett 0'08", Dugtrio 2'04", Meowth 1'04", Psyduck 2'07", Mankey 1'08", Growlithe 2'04", Poliwag 2'00", Abra 2'11", Machop 2'07", Bellsprout 2'04", Tentacool 2'11", Geodude 1'04", Magnemite 1'00", Farfetch'd 2'07", Grimer 2'11", Shellder 1'00", Krabby 1'04", Voltorb 1'08", Exeggcute 1'04", Cubone 1'04", Koffing 2'00", Horsea 1'04", Goldeen 2'00", Staryu 2'07", Magikarp 2'11", Ditto 1'00", Eevee 1'00", Jolteon 2'07", Flareon 2'11", Porygon 2'07", Omanyte 1'04", Kabuto 1'08", Mew 1'04".

**Generation II (52):** Chikorita 2'11", Cyndaquil 1'08", Quilava 2'11", Totodile 2'00", Sentret 2'07", Hoothoot 2'04", Spinarak 1'08", Chinchou 1'08", Pichu 1'00", Cleffa 1'00", Igglybuff 1'00", Togepi 1'00", Togetic 2'00", Natu 0'08", Mareep 2'00", Flaaffy 2'07", Bellossom 1'04", Marill 1'04", Azumarill 2'07", Hoppip 1'04", Skiploom 2'00", Jumpluff 2'07", Aipom 2'07", Sunkern 1'00", Sunflora 2'07", Wooper 1'04", Espeon 2'11", Murkrow 1'08", Misdreavus 2'04", Unown 1'08", Pineco 2'00", Snubbull 2'00", Qwilfish 1'08", Shuckle 2'00", Sneasel 2'11", Teddiursa 2'00", Slugma 2'04", Magcargo 2'07", Swinub 1'04", Corsola 2'00", Remoraid 2'00", Octillery 2'11", Delibird 2'11", Houndour 2'00", Phanpy 1'08", Porygon2 2'00", Tyrogue 2'04", Smoochum 1'04", Elekid 2'00", Magby 2'04", Larvitar 2'00", Celebi 2'00".

**Generation III (67):** Treecko 1'08", Grovyle 2'11", Torchic 1'04", Combusken 2'11", Mudkip 1'04", Marshtomp 2'04", Poochyena 1'08", Zigzagoon 1'04", Linoone 1'08", Wurmple 1'00", Silcoon 2'00", Cascoon 2'04", Lotad 1'08", Seedot 1'08", Taillow 1'00", Swellow 2'04", Wingull 2'00", Ralts 1'04", Kirlia 2'07", Surskit 1'08", Masquerain 2'07", Shroomish 1'04", Slakoth 2'07", Nincada 1'08", Ninjask 2'07", Shedinja 2'07", Whismur 2'00", Azurill 0'08", Skitty 2'00", Sableye 1'08", Mawile 2'00", Aron 1'04", Lairon 2'11", Meditite 2'00", Electrike 2'00", Plusle 1'04", Minun 1'04", Volbeat 2'04", Illumise 2'00", Roselia 1'00", Gulpin 1'04", Carvanha 2'07", Numel 2'04", Torkoal 1'08", Spoink 2'04", Grumpig 2'11", Trapinch 2'04", Cacnea 1'04", Swablu 1'04", Barboach 1'04", Whiscash 2'11", Corphish 2'00", Baltoy 1'08", Anorith 2'04", Feebas 2'00", Castform 1'00", Shuppet 2'00", Duskull 2'07", Chimecho 2'00", Wynaut 2'00", Snorunt 2'04", Spheal 2'07", Clamperl 1'04", Luvdisc 2'00", Bagon 2'00", Beldum 2'00", Jirachi 1'00".

**Generation IV (53):** Turtwig 1'04", Chimchar 1'08", Monferno 2'11", Piplup 1'04", Prinplup 2'07", Starly 1'00", Staravia 2'00", Bidoof 1'08", Kricketot 1'00", Shinx 1'08", Luxio 2'11", Budew 0'08", Roserade 2'11", Cranidos 2'11", Shieldon 1'08", Burmy 0'08", Wormadam 1'08", Mothim 2'11", Combee 1'00", Pachirisu 1'04", Buizel 2'04", Cherubi 1'04", Cherrim 1'08", Shellos 1'00", Gastrodon 2'11", Drifloon 1'04", Buneary 1'04", Mismagius 2'11", Honchkrow 2'11", Glameow 1'08", Chingling 0'08", Stunky 1'04", Bronzor 1'08", Bonsly 1'08", Mime Jr. 2'00", Happiny 2'00", Chatot 1'08", Gible 2'04", Munchlax 2'00", Riolu 2'04", Hippopotas 2'07", Skorupi 2'07", Croagunk 2'04", Finneon 1'04", Glaceon 2'07", Porygon-Z 2'11", Rotom 1'00", Uxie 1'00", Mesprit 1'00", Azelf 1'00", Phione 1'04", Manaphy 1'00", Shaymin 0'08".

**Generation V (76):** Victini 1'04", Snivy 2'00", Servine 2'07", Tepig 1'08", Oshawott 1'08", Dewott 2'07", Patrat 1'08", Lillipup 1'04", Herdier 2'11", Purrloin 1'04", Pansage 2'00", Pansear 2'00", Panpour 2'00", Munna 2'00", Pidove 1'00", Tranquill 2'00", Blitzle 2'07", Roggenrola 1'04", Boldore 2'11", Woobat 1'04", Swoobat 2'11", Drilbur 1'00", Excadrill 2'04", Timburr 2'00", Tympole 1'08", Palpitoad 2'07", Sewaddle 1'00", Swadloon 1'08", Venipede 1'04", Cottonee 1'00", Whimsicott 2'04", Petilil 1'08", Sandile 2'04", Darumaka 2'00", Dwebble 1'00", Scraggy 2'00", Yamask 1'08", Tirtouga 2'04", Archen 1'08", Trubbish 2'00", Zorua 2'04", Minccino 1'04", Cinccino 1'08", Gothita 1'04", Gothorita 2'04", Solosis 1'00", Duosion 2'00", Ducklett 1'08", Vanillite 1'04", Deerling 2'00", Emolga 1'04", Karrablast 1'08", Foongus 0'08", Amoonguss 2'00", Joltik 0'04", Galvantula 2'07", Ferroseed 2'00", Klink 1'00", Klang 2'00", Klinklang 2'00", Tynamo 0'08", Elgyem 1'08", Litwick 1'00", Lampent 2'00", Axew 2'00", Cubchoo 1'08", Shelmet 1'04", Accelgor 2'07", Stunfisk 2'04", Mienfoo 2'11", Pawniard 1'08", Rufflet 1'08", Vullaby 1'08", Durant 1'00", Deino 2'07", Meloetta 2'00".

**Generation VI (41):** Chespin 1'04", Quilladin 2'04", Fennekin 1'04", Froakie 1'00", Frogadier 2'00", Bunnelby 1'04", Fletchling 1'00", Fletchinder 2'04", Scatterbug 1'00", Spewpa 1'00", Litleo 2'00", Flabébé 0'04", Floette 0'08", Skiddo 2'11", Pancham 2'00", Espurr 1'00", Meowstic 2'00", Honedge 2'07", Doublade 2'07", Spritzee 0'08", Aromatisse 2'07", Swirlix 1'04", Slurpuff 2'07", Inkay 1'04", Binacle 1'08", Skrelp 1'08", Clauncher 1'08", Helioptile 1'08", Tyrunt 2'07", Hawlucha 2'07", Dedenne 0'08", Carbink 1'00", Goomy 1'00", Sliggoo 2'07", Klefki 0'08", Phantump 1'04", Pumpkaboo 1'04", Gourgeist 2'11", Noibat 1'08", Diancie 2'04", Hoopa 1'08".

**Generation VII (45):** Rowlet 1'00", Dartrix 2'04", Litten 1'04", Torracat 2'04", Popplio 1'04", Brionne 2'00", Pikipek 1'00", Trumbeak 2'00", Yungoos 1'04", Gumshoos 2'04", Grubbin 1'04", Charjabug 1'08", Crabrawler 2'00", Oricorio 2'00", Cutiefly 0'04", Ribombee 0'08", Rockruff 1'08", Lycanroc 2'07", Wishiwashi 0'08", Mareanie 1'04", Toxapex 2'04", Dewpider 1'00", Fomantis 1'00", Lurantis 2'11", Morelull 0'08", Salandit 2'00", Stufful 1'08", Bounsweet 1'00", Steenee 2'04", Comfey 0'04", Wimpod 1'08", Sandygast 1'08", Pyukumuku 1'00", Minior 1'00", Komala 1'04", Togedemaru 1'00", Mimikyu 0'08", Bruxish 2'11", Jangmo-o 2'00", Cosmog 0'08", Cosmoem 0'04", Kartana 1'00", Marshadow 2'04", Poipole 2'00", Meltan 0'08".

**Generation VIII (44):** Grookey 1'00", Thwackey 2'04", Scorbunny 1'00", Raboot 2'00", Sobble 1'00", Drizzile 2'04", Skwovet 1'00", Greedent 2'00", Rookidee 0'08", Corvisquire 2'07", Blipbug 1'04", Dottler 1'04", Orbeetle 1'04", Nickit 2'00", Gossifleur 1'04", Eldegoss 1'08", Wooloo 2'00", Chewtle 1'00", Yamper 1'00", Rolycoly 1'00", Applin 0'08", Flapple 1'00", Appletun 1'04", Cramorant 2'07", Arrokuda 1'08", Toxel 1'04", Sizzlipede 2'04", Clobbopus 2'00", Sinistea 0'04", Polteageist 0'08", Hatenna 1'04", Hattrem 2'00", Impidimp 1'04", Morgrem 2'07", Perrserker 2'07", Sirfetch'd 2'07", Milcery 0'08", Alcremie 1'00", Pincurchin 1'00", Snom 1'00", Indeedee 2'11", Morpeko 1'00", Dreepy 1'08", Kubfu 2'00".

**Generation IX (49):** Sprigatito 1'04", Floragato 2'11", Fuecoco 1'04", Quaxly 1'08", Lechonk 1'08", Tarountula 1'00", Nymble 0'08", Pawmi 1'00", Pawmo 1'04", Pawmot 2'11", Tandemaus 1'00", Maushold 1'00", Fidough 1'00", Dachsbun 1'08", Smoliv 1'00", Dolliv 2'00", Squawkabilly 2'00", Nacli 1'04", Naclstack 2'00", Charcadet 2'00", Tadbulb 1'00", Wattrel 1'04", Maschiff 1'08", Shroodle 0'08", Grafaiai 2'04", Bramblin 2'00", Toedscool 2'11", Capsakid 1'00", Scovillain 2'11", Rellor 0'08", Rabsca 1'00", Flittle 0'08", Tinkatink 1'04", Tinkatuff 2'04", Tinkaton 2'04", Glimmet 2'04", Greavard 2'00", Tatsugiri 1'00", Iron Treads 2'11", Iron Bundle 2'00", Frigibax 1'08", Arctibax 2'07", Gimmighoul 1'00", Chi-Yu 1'04", Dipplin 1'04", Poltchageist 0'04", Sinistcha 0'08", Terapagos 0'08", Pecharunt 1'00".

</details>

<details>
<summary><b>Can't fly you (under 2'06"): 395 species</b></summary>

In FLIGHT, that is. The game's own FLY to a town works for all of them that know it.

**Generation I (42):** Bulbasaur 2'04", Charmander 2'00", Squirtle 1'08", Caterpie 1'00", Metapod 2'04", Weedle 1'00", Kakuna 2'00", Pidgey 1'00", Rattata 1'00", Raticate 2'04", Spearow 1'00", Pikachu 1'04", Sandshrew 2'00", Nidoran♀ 1'04", Nidoran♂ 1'08", Clefairy 2'00", Vulpix 2'00", Jigglypuff 1'08", Oddish 1'08", Paras 1'00", Diglett 0'08", Dugtrio 2'04", Meowth 1'04", Mankey 1'08", Growlithe 2'04", Poliwag 2'00", Bellsprout 2'04", Geodude 1'04", Magnemite 1'00", Shellder 1'00", Krabby 1'04", Voltorb 1'08", Exeggcute 1'04", Cubone 1'04", Koffing 2'00", Horsea 1'04", Goldeen 2'00", Ditto 1'00", Eevee 1'00", Omanyte 1'04", Kabuto 1'08", Mew 1'04".

**Generation II (39):** Cyndaquil 1'08", Totodile 2'00", Hoothoot 2'04", Spinarak 1'08", Chinchou 1'08", Pichu 1'00", Cleffa 1'00", Igglybuff 1'00", Togepi 1'00", Togetic 2'00", Natu 0'08", Mareep 2'00", Bellossom 1'04", Marill 1'04", Hoppip 1'04", Skiploom 2'00", Sunkern 1'00", Wooper 1'04", Murkrow 1'08", Misdreavus 2'04", Unown 1'08", Pineco 2'00", Snubbull 2'00", Qwilfish 1'08", Shuckle 2'00", Teddiursa 2'00", Slugma 2'04", Swinub 1'04", Corsola 2'00", Remoraid 2'00", Houndour 2'00", Phanpy 1'08", Porygon2 2'00", Tyrogue 2'04", Smoochum 1'04", Elekid 2'00", Magby 2'04", Larvitar 2'00", Celebi 2'00".

**Generation III (54):** Treecko 1'08", Torchic 1'04", Mudkip 1'04", Marshtomp 2'04", Poochyena 1'08", Zigzagoon 1'04", Linoone 1'08", Wurmple 1'00", Silcoon 2'00", Cascoon 2'04", Lotad 1'08", Seedot 1'08", Taillow 1'00", Swellow 2'04", Wingull 2'00", Ralts 1'04", Surskit 1'08", Shroomish 1'04", Nincada 1'08", Whismur 2'00", Azurill 0'08", Skitty 2'00", Sableye 1'08", Mawile 2'00", Aron 1'04", Meditite 2'00", Electrike 2'00", Plusle 1'04", Minun 1'04", Volbeat 2'04", Illumise 2'00", Roselia 1'00", Gulpin 1'04", Numel 2'04", Torkoal 1'08", Spoink 2'04", Trapinch 2'04", Cacnea 1'04", Swablu 1'04", Barboach 1'04", Corphish 2'00", Baltoy 1'08", Anorith 2'04", Feebas 2'00", Castform 1'00", Shuppet 2'00", Chimecho 2'00", Wynaut 2'00", Snorunt 2'04", Clamperl 1'04", Luvdisc 2'00", Bagon 2'00", Beldum 2'00", Jirachi 1'00".

**Generation IV (40):** Turtwig 1'04", Chimchar 1'08", Piplup 1'04", Starly 1'00", Staravia 2'00", Bidoof 1'08", Kricketot 1'00", Shinx 1'08", Budew 0'08", Shieldon 1'08", Burmy 0'08", Wormadam 1'08", Combee 1'00", Pachirisu 1'04", Buizel 2'04", Cherubi 1'04", Cherrim 1'08", Shellos 1'00", Drifloon 1'04", Buneary 1'04", Glameow 1'08", Chingling 0'08", Stunky 1'04", Bronzor 1'08", Bonsly 1'08", Mime Jr. 2'00", Happiny 2'00", Chatot 1'08", Gible 2'04", Munchlax 2'00", Riolu 2'04", Croagunk 2'04", Finneon 1'04", Rotom 1'00", Uxie 1'00", Mesprit 1'00", Azelf 1'00", Phione 1'04", Manaphy 1'00", Shaymin 0'08".

**Generation V (65):** Victini 1'04", Snivy 2'00", Tepig 1'08", Oshawott 1'08", Patrat 1'08", Lillipup 1'04", Purrloin 1'04", Pansage 2'00", Pansear 2'00", Panpour 2'00", Munna 2'00", Pidove 1'00", Tranquill 2'00", Roggenrola 1'04", Woobat 1'04", Drilbur 1'00", Excadrill 2'04", Timburr 2'00", Tympole 1'08", Sewaddle 1'00", Swadloon 1'08", Venipede 1'04", Cottonee 1'00", Whimsicott 2'04", Petilil 1'08", Sandile 2'04", Darumaka 2'00", Dwebble 1'00", Scraggy 2'00", Yamask 1'08", Tirtouga 2'04", Archen 1'08", Trubbish 2'00", Zorua 2'04", Minccino 1'04", Cinccino 1'08", Gothita 1'04", Gothorita 2'04", Solosis 1'00", Duosion 2'00", Ducklett 1'08", Vanillite 1'04", Deerling 2'00", Emolga 1'04", Karrablast 1'08", Foongus 0'08", Amoonguss 2'00", Joltik 0'04", Ferroseed 2'00", Klink 1'00", Klang 2'00", Klinklang 2'00", Tynamo 0'08", Elgyem 1'08", Litwick 1'00", Lampent 2'00", Axew 2'00", Cubchoo 1'08", Shelmet 1'04", Stunfisk 2'04", Pawniard 1'08", Rufflet 1'08", Vullaby 1'08", Durant 1'00", Meloetta 2'00".

**Generation VI (32):** Chespin 1'04", Quilladin 2'04", Fennekin 1'04", Froakie 1'00", Frogadier 2'00", Bunnelby 1'04", Fletchling 1'00", Fletchinder 2'04", Scatterbug 1'00", Spewpa 1'00", Litleo 2'00", Flabébé 0'04", Floette 0'08", Pancham 2'00", Espurr 1'00", Meowstic 2'00", Spritzee 0'08", Swirlix 1'04", Inkay 1'04", Binacle 1'08", Skrelp 1'08", Clauncher 1'08", Helioptile 1'08", Dedenne 0'08", Carbink 1'00", Goomy 1'00", Klefki 0'08", Phantump 1'04", Pumpkaboo 1'04", Noibat 1'08", Diancie 2'04", Hoopa 1'08".

**Generation VII (42):** Rowlet 1'00", Dartrix 2'04", Litten 1'04", Torracat 2'04", Popplio 1'04", Brionne 2'00", Pikipek 1'00", Trumbeak 2'00", Yungoos 1'04", Gumshoos 2'04", Grubbin 1'04", Charjabug 1'08", Crabrawler 2'00", Oricorio 2'00", Cutiefly 0'04", Ribombee 0'08", Rockruff 1'08", Wishiwashi 0'08", Mareanie 1'04", Toxapex 2'04", Dewpider 1'00", Fomantis 1'00", Morelull 0'08", Salandit 2'00", Stufful 1'08", Bounsweet 1'00", Steenee 2'04", Comfey 0'04", Wimpod 1'08", Sandygast 1'08", Pyukumuku 1'00", Minior 1'00", Komala 1'04", Togedemaru 1'00", Mimikyu 0'08", Jangmo-o 2'00", Cosmog 0'08", Cosmoem 0'04", Kartana 1'00", Marshadow 2'04", Poipole 2'00", Meltan 0'08".

**Generation VIII (38):** Grookey 1'00", Thwackey 2'04", Scorbunny 1'00", Raboot 2'00", Sobble 1'00", Drizzile 2'04", Skwovet 1'00", Greedent 2'00", Rookidee 0'08", Blipbug 1'04", Dottler 1'04", Orbeetle 1'04", Nickit 2'00", Gossifleur 1'04", Eldegoss 1'08", Wooloo 2'00", Chewtle 1'00", Yamper 1'00", Rolycoly 1'00", Applin 0'08", Flapple 1'00", Appletun 1'04", Arrokuda 1'08", Toxel 1'04", Sizzlipede 2'04", Clobbopus 2'00", Sinistea 0'04", Polteageist 0'08", Hatenna 1'04", Hattrem 2'00", Impidimp 1'04", Milcery 0'08", Alcremie 1'00", Pincurchin 1'00", Snom 1'00", Morpeko 1'00", Dreepy 1'08", Kubfu 2'00".

**Generation IX (43):** Sprigatito 1'04", Fuecoco 1'04", Quaxly 1'08", Lechonk 1'08", Tarountula 1'00", Nymble 0'08", Pawmi 1'00", Pawmo 1'04", Tandemaus 1'00", Maushold 1'00", Fidough 1'00", Dachsbun 1'08", Smoliv 1'00", Dolliv 2'00", Squawkabilly 2'00", Nacli 1'04", Naclstack 2'00", Charcadet 2'00", Tadbulb 1'00", Wattrel 1'04", Maschiff 1'08", Shroodle 0'08", Grafaiai 2'04", Bramblin 2'00", Capsakid 1'00", Rellor 0'08", Rabsca 1'00", Flittle 0'08", Tinkatink 1'04", Tinkatuff 2'04", Tinkaton 2'04", Glimmet 2'04", Greavard 2'00", Tatsugiri 1'00", Iron Bundle 2'00", Frigibax 1'08", Gimmighoul 1'00", Chi-Yu 1'04", Dipplin 1'04", Poltchageist 0'04", Sinistcha 0'08", Terapagos 0'08", Pecharunt 1'00".

</details>

<details>
<summary><b>Not drawn under you on the water (under 2'00"): 261 species</b></summary>

They surf all the same, as the game draws it.

**Generation I (28):** Squirtle 1'08", Caterpie 1'00", Weedle 1'00", Pidgey 1'00", Rattata 1'00", Spearow 1'00", Pikachu 1'04", Nidoran♀ 1'04", Nidoran♂ 1'08", Jigglypuff 1'08", Oddish 1'08", Paras 1'00", Diglett 0'08", Meowth 1'04", Mankey 1'08", Geodude 1'04", Magnemite 1'00", Shellder 1'00", Krabby 1'04", Voltorb 1'08", Exeggcute 1'04", Cubone 1'04", Horsea 1'04", Ditto 1'00", Eevee 1'00", Omanyte 1'04", Kabuto 1'08", Mew 1'04".

**Generation II (19):** Cyndaquil 1'08", Spinarak 1'08", Chinchou 1'08", Pichu 1'00", Cleffa 1'00", Igglybuff 1'00", Togepi 1'00", Natu 0'08", Bellossom 1'04", Marill 1'04", Hoppip 1'04", Sunkern 1'00", Wooper 1'04", Murkrow 1'08", Unown 1'08", Qwilfish 1'08", Swinub 1'04", Phanpy 1'08", Smoochum 1'04".

**Generation III (29):** Treecko 1'08", Torchic 1'04", Mudkip 1'04", Poochyena 1'08", Zigzagoon 1'04", Linoone 1'08", Wurmple 1'00", Lotad 1'08", Seedot 1'08", Taillow 1'00", Ralts 1'04", Surskit 1'08", Shroomish 1'04", Nincada 1'08", Azurill 0'08", Sableye 1'08", Aron 1'04", Plusle 1'04", Minun 1'04", Roselia 1'00", Gulpin 1'04", Torkoal 1'08", Cacnea 1'04", Swablu 1'04", Barboach 1'04", Baltoy 1'08", Castform 1'00", Clamperl 1'04", Jirachi 1'00".

**Generation IV (32):** Turtwig 1'04", Chimchar 1'08", Piplup 1'04", Starly 1'00", Bidoof 1'08", Kricketot 1'00", Shinx 1'08", Budew 0'08", Shieldon 1'08", Burmy 0'08", Wormadam 1'08", Combee 1'00", Pachirisu 1'04", Cherubi 1'04", Cherrim 1'08", Shellos 1'00", Drifloon 1'04", Buneary 1'04", Glameow 1'08", Chingling 0'08", Stunky 1'04", Bronzor 1'08", Bonsly 1'08", Chatot 1'08", Finneon 1'04", Rotom 1'00", Uxie 1'00", Mesprit 1'00", Azelf 1'00", Phione 1'04", Manaphy 1'00", Shaymin 0'08".

**Generation V (39):** Victini 1'04", Tepig 1'08", Oshawott 1'08", Patrat 1'08", Lillipup 1'04", Purrloin 1'04", Pidove 1'00", Roggenrola 1'04", Woobat 1'04", Drilbur 1'00", Tympole 1'08", Sewaddle 1'00", Swadloon 1'08", Venipede 1'04", Cottonee 1'00", Petilil 1'08", Dwebble 1'00", Yamask 1'08", Archen 1'08", Minccino 1'04", Cinccino 1'08", Gothita 1'04", Solosis 1'00", Ducklett 1'08", Vanillite 1'04", Emolga 1'04", Karrablast 1'08", Foongus 0'08", Joltik 0'04", Klink 1'00", Tynamo 0'08", Elgyem 1'08", Litwick 1'00", Cubchoo 1'08", Shelmet 1'04", Pawniard 1'08", Rufflet 1'08", Vullaby 1'08", Durant 1'00".

**Generation VI (25):** Chespin 1'04", Fennekin 1'04", Froakie 1'00", Bunnelby 1'04", Fletchling 1'00", Scatterbug 1'00", Spewpa 1'00", Flabébé 0'04", Floette 0'08", Espurr 1'00", Spritzee 0'08", Swirlix 1'04", Inkay 1'04", Binacle 1'08", Skrelp 1'08", Clauncher 1'08", Helioptile 1'08", Dedenne 0'08", Carbink 1'00", Goomy 1'00", Klefki 0'08", Phantump 1'04", Pumpkaboo 1'04", Noibat 1'08", Hoopa 1'08".

**Generation VII (29):** Rowlet 1'00", Litten 1'04", Popplio 1'04", Pikipek 1'00", Yungoos 1'04", Grubbin 1'04", Charjabug 1'08", Cutiefly 0'04", Ribombee 0'08", Rockruff 1'08", Wishiwashi 0'08", Mareanie 1'04", Dewpider 1'00", Fomantis 1'00", Morelull 0'08", Stufful 1'08", Bounsweet 1'00", Comfey 0'04", Wimpod 1'08", Sandygast 1'08", Pyukumuku 1'00", Minior 1'00", Komala 1'04", Togedemaru 1'00", Mimikyu 0'08", Cosmog 0'08", Cosmoem 0'04", Kartana 1'00", Meltan 0'08".

**Generation VIII (28):** Grookey 1'00", Scorbunny 1'00", Sobble 1'00", Skwovet 1'00", Rookidee 0'08", Blipbug 1'04", Dottler 1'04", Orbeetle 1'04", Gossifleur 1'04", Eldegoss 1'08", Chewtle 1'00", Yamper 1'00", Rolycoly 1'00", Applin 0'08", Flapple 1'00", Appletun 1'04", Arrokuda 1'08", Toxel 1'04", Sinistea 0'04", Polteageist 0'08", Hatenna 1'04", Impidimp 1'04", Milcery 0'08", Alcremie 1'00", Pincurchin 1'00", Snom 1'00", Morpeko 1'00", Dreepy 1'08".

**Generation IX (32):** Sprigatito 1'04", Fuecoco 1'04", Quaxly 1'08", Lechonk 1'08", Tarountula 1'00", Nymble 0'08", Pawmi 1'00", Pawmo 1'04", Tandemaus 1'00", Maushold 1'00", Fidough 1'00", Dachsbun 1'08", Smoliv 1'00", Nacli 1'04", Tadbulb 1'00", Wattrel 1'04", Maschiff 1'08", Shroodle 0'08", Capsakid 1'00", Rellor 0'08", Rabsca 1'00", Flittle 0'08", Tinkatink 1'04", Tatsugiri 1'00", Frigibax 1'08", Gimmighoul 1'00", Chi-Yu 1'04", Dipplin 1'04", Poltchageist 0'04", Sinistcha 0'08", Terapagos 0'08", Pecharunt 1'00".

</details>

</details>

## Achievements

With **Recomp Achievements**
([ElvieBlooms/recomp_achievements](https://github.com/ElvieBlooms/recomp_achievements))
installed too, Free Roam adds achievements of its own, in their own
**FREE ROAM** tab of the TROPHIES menu. HeartGold, SoulSilver, Black and White need version
3.0.0 of it. Without Recomp Achievements nothing changes: Free Roam doesn't need it.

| Achievement | What to do | Games |
| --- | --- | --- |
| **Absolute Peak** | Land on the tallest building: Silph Co. Tower (Red / Blue / Yellow: its roof; FireRed / LeafGreen: its glass dome only), Goldenrod Radio Tower (Gold / Silver / Crystal: its tall left section; HeartGold / SoulSilver: its roof), Devon Corp Tower (its raised centre only), Black / White: the beam across the towers of Skyarrow Bridge | all |
| **Get Down From There!** | Land on a building's rooftop | all |
| **Rooftop Regular** | Land on 25 different roofs in one game | all |
| **Masked Menace** | Land on 50 different roofs in one game | all |
| **Fine, Stay Up There** | Save on a roof, a rock, a clifftop or anything else you can land on up high | all |
| **Splashdown** | Land on open water from a flight and surf on your Pokémon's back | all |
| **Nice View Up Here** | Fly for 5 minutes without landing once | all |
| **Tourist Trap** | Fly over the Safari Zone without landing (60 cells of it, one flight) | the GBA games |
| **Town Map Tourist** | Fly to every town using the MAP flight | all |
| **Sightseer** | Fly around in every town in one region, in FLIGHT | all |
| **They Can Fly Now?** | Fly around in FLIGHT on a Pokémon that can't normally learn Fly | all |
| **They Can Swim Now?** | Surf around on a Pokémon that can't normally learn Surf | all |
| **Slow and Steady** | Play for 10 minutes with TRUE PACE on | all |
| **Perfect Balance** | Walk along 10 of the four-stone buoys in the water in one stay. HeartGold / SoulSilver: land on 3 wave-breakers at Goldenrod's shore in a row, without touching the ground | Gold / Silver / Crystal, HeartGold / SoulSilver |
| **Aura Farming** | Land on a single rock with nothing but water around it | Gold / Silver / Crystal, Ruby / Sapphire / Emerald, HeartGold / SoulSilver, Black / White |
| **The Forbidden Zone** | Fly over, and surf in, an area normal play can't reach (any two places, any time apart) | all |
| **Time Traveler?** | Land on the shrine in Ilex Forest | Gold / Silver / Crystal, HeartGold / SoulSilver |
| **A Whole New World** | Fly between Johto and Kanto over the mountains that part them, in one flight | Gold / Silver / Crystal, HeartGold / SoulSilver |
| **Hole in One** | Land in the pit on Cinnabar Island | HeartGold / SoulSilver |

Unova's own (1.9.91), in Black and White:

| Achievement | What to do |
| --- | --- |
| **Concrete Jungle** | Land on 10 different towers in Castelia City |
| **Bridge Inspector** | Land on Skyarrow, Driftveil, Tubeline, Marvelous and Village Bridge |
| **Truth and Ideals** | Fly on Reshiram or Zekrom |
| **Cleared for Takeoff** | Land on a plane at Mistralton's runway, then take off again |
| **For Whom the Bell Tolls** | Land at the top of Celestial Tower |
| **Stowaway** | Land on the Royal Unova while it's at the pier |

Riding (1.3.0):

| Achievement | What to do | Games |
| --- | --- | --- |
| **Bull in a China Shop** | Ride a Tauros, Miltank or Bouffalant inside a Poké Mart or department store (Celadon, Goldenrod, Lilycove); Black / White: inside Shopping Mall Nine | all |
| **Who's Blocking Now?** | Ride a Snorlax over the spot where the sleeping Snorlax blocked the way (Routes 12 and 16; Gold / Silver / Crystal and HeartGold / SoulSilver: outside Diglett's Cave in Vermilion) | Red / Blue / Yellow, Gold / Silver / Crystal, FireRed / LeafGreen, HeartGold / SoulSilver |
| **Rock and Roll** | Ride an Onix or Steelix through Rock Tunnel (Johto: or Union Cave; Ruby / Sapphire / Emerald: Granite Cave; Black / White: Twist Mountain) | all |
| **Where It Belongs** | Fly on Ho-Oh over Ecruteak City or on Lugia over the Whirl Islands (Route 41); Ruby / Sapphire / Emerald: on Rayquaza over Sky Pillar (Route 131) | Gold / Silver / Crystal, HeartGold / SoulSilver, Ruby / Sapphire / Emerald |
| **Whale Watching** | Surf on a Wailord | all |
| **Ride Pager** | Ride a Tauros or Machamp, surf on a Lapras or Sharpedo, and fly on a Charizard (in FLIGHT), in any order | all |
| **Big Enough** | Ride a Pokémon shorter than 3'6" | all |
| **Victory Lap** | Ride your Pokémon 10 tiles from the Champion's room into the Hall of Fame, without getting off (the Hall of Fame's own walk is scripted and counts) | all |
| **Heavy Hooves** | Ride a Camerupt or Mudsdale on Mt. Chimney's summit | Ruby / Sapphire / Emerald |
| **Rhyhorn Racing** | Ride a Rhyhorn the full length of a route without stopping: in at one end and out the other, never standing still for more than about ¾ of a second. (Since 1.9.91 a route that bends counts too: out to another place than the one you came from) | all |
| **Oh No, Not Again...** | Ride into a Pokémon Center with a massive follower (taller than 20 feet) 5 times | all |

Black and White have no Who's Blocking Now?, Where It Belongs, Heavy Hooves, Perfect Balance,
Time Traveler?, A Whole New World, Hole in One or Tourist Trap: nothing in Unova fits them.

Species are told by national Pokédex number, so with National Dex (Gen 3)
installed, its Pokémon count wherever they turn up. Inside counts only once
you've moved a step on its back.

How each is judged:

- **Absolute Peak** counts these cells only: Saffron City 16-23 x 10-11 (Red /
  Blue / Yellow), Goldenrod City 4-5 x 4 (Gold / Silver / Crystal), Saffron
  City 32-34 x 17-20 (FireRed / LeafGreen) and Rustboro City 10-13 x 7-9
  (Ruby / Sapphire / Emerald). The sides of Silph Co. (FireRed / LeafGreen)
  and Devon Corp are still roofs to land on; they just aren't the peak. The
  row above Silph Co.'s dome is the street behind the building, so it's
  ground, not roof. Landing on the peak counts, and so does walking onto it
  along the roof (from Silph Co.'s side onto its dome, say).
- **HeartGold, SoulSilver, Black and White** (1.9.91) count from the moment both mods are in.
  What you did before doesn't count. Any roof that can be landed on is a roof; trucks, ships,
  rocks and bridges are not.
- **Different roofs** are told apart by the whole roof: landing twice on one
  building counts once, wherever on it you land. The roofs you've landed on
  are kept in your save. Fortree City's palm trees can be landed on, but
  they're trees, not rooftops, so they don't count.
- **Town Map Tourist** counts the towns the game's own FLY takes you to (MAP
  at the FLIGHT / MAP question, or FLY in the air), never a Teleport, a walk
  or a warp: Kanto's 11 on Red / Blue / Yellow (Indigo Plateau included),
  Johto's 10 and Kanto's 10 on Gold / Silver / Crystal, Kanto's 11 and the
  seven Sevii Islands on FireRed / LeafGreen, Hoenn's 16 on Ruby / Sapphire
  / Emerald, Johto's and Kanto's towns on HeartGold / SoulSilver, and Unova's 13 on Black /
  White (Black City or White Forest is one; Anville Town isn't). **Sightseer** counts the same towns flown over in FLIGHT, and
  one whole region is enough (Johto or Kanto; Kanto or the Sevii Islands; Unova).
- **Around** (They Can Fly / Swim Now?) is five seconds in the air or on the
  water. "Can't normally learn it" is read from the game's own TM / HM and
  level-up data for that species, so a Pokémon given FLY or SURF by a cheat,
  or by a mod like QoL Comp, counts; MAP's FLY never does.
- **Slow and Steady** counts only while TRUE PACE is on, and after the START
  menu it waits until you've actually moved again.
- **Perfect Balance**: the buoys are Johto's water cells of four small
  stones (Routes 26, 27, 32, 34, 40, 41, Cherrygrove, Olivine, Cianwood).
  Land on one and walk along the line.
- **Aura Farming**: a GBA small round rock, or a Johto round boulder, with
  water on every side; on the DS games, a sea rock with open water about it. Red / Blue / Yellow and FireRed / LeafGreen have no
  rock you can land on out at sea (their sea rocks are the pointed kind), so
  it isn't on their lists.
- **The Forbidden Zone**: out of bounds is inside the map but outside the play
  area: ground nobody can ever walk to (a plateau) and water nobody can ever
  swim to (the sea behind a line of rocks), from any town, through any door and
  with every field move. What is only closed for now doesn't count, and nothing
  past a map's edge does. Both halves are kept in your save, so they can come
  any time apart.

Achievement records are kept by Recomp Achievements under the provider id
`free-roam`. Free Roam keeps the roofs and towns it has counted in its own
save data, so they rewind and travel with your save.

## Things to know

- The **smooth scroll** holds the player steady by drawing the frame in
  layers. Anything that needs the whole frame mid-draw (the GBA games'
  weather tint, lightning flash, orb glow, mosaic, battle transition and door
  wipe, or a mod's screen effect) gets it whole: that frame is simply drawn
  without the sub-pixel hold.
- On Gen 3, the **bicycle** rides free too, as of 1.6.0. FireRed and
  LeafGreen's goes at its own speed. Ruby, Sapphire and Emerald's Mach Bike
  gathers speed and rolls on when you let go, and their Acro Bike keeps its
  steady pace. Over the tiles those two are made for (rails, bumpy and muddy
  slopes, cracked floors), and for the Acro Bike's tricks on B, you're lined up
  with the tile and the game's own bicycle takes over until you're off them.
- **Ice, currents, spinner arrows, slides, waterfalls and whirlpools** keep the
  game's own tile-by-tile movement, so puzzles and story routes work exactly as
  intended. They act like a wall until you push straight into one; you are
  then lined up with the tile and the game takes over until you step off.
- **Cycling Road** rolls you down its hill as in the game, on every game that
  has one; on Red/Blue/Yellow and FireRed/LeafGreen you can steer freely on it.
- Ledge jumps, boulder pushes and (on Gen 3) the hop off the surf blob are the
  game's own moves. Pushing diagonally along a ledge or a shore slides you
  along it; push straight in to jump or land.
- Mods that change collision (such as a walk-through-walls cheat) work with the
  free walk the same way they work with the normal one. On Ruby, Sapphire,
  Emerald, FireRed and LeafGreen that includes diagonals, and a mod that takes
  over the game's own step (GameShark's WALL WALK) gets its say whenever the
  game would refuse a step the free walk was let into.
- Reloading mods in a running game (the dev build's F5 hot reload) keeps Free
  Roam working: the walk, FLIGHT, a perch you're standing on, and the
  follower mods' links all carry over to the reloaded mods.
- Talking to your follower (Yellow's Pikachu, a follower mod's companion)
  works when it stands on the tile you are facing, the same as before.
- You can always walk through your follower, even when it's out of sight
  (during a flight or surf ride, or recalled by its mod). The exception is
  Yellow's story scenes, where Pikachu stays put and solid as in the game.
- If anything looks wrong with you or your follower, set `FREE ROAM` to OFF. The
  normal walk returns for both on the next frame.
- **Flight** works with `FREE ROAM` on or off; after landing you walk the way
  `FREE ROAM` says.
- **Field moves in the party menu:**
  - In the air and on a roof or rock, every field move is hidden except FLY
    and the game's own SOFTBOILED and MILK DRINK. The SELECT item (the
    bicycle) waits until you're back on the ground.
  - While surfing or diving, only the game's own field moves (the moves your
    Pokémon really knows) are shown, plus FLY and SWEET SCENT. A field move a
    mod adds for a Pokémon that doesn't know it (like QoL Comp's) is hidden
    on the water, except FLY and SWEET SCENT.
  - This applies whether `FLIGHT` is on or off.
- On the GBA games a few odd roofs still aren't on the list (the domes of
  Sootopolis' houses in part, the Weather Institute's dome), so you dip
  there instead of landing.
- On Red/Blue/Yellow and Gold/Silver/Crystal the Pokémon you ride is drawn
  where your player is drawn, so someone standing just below you can be
  drawn over its lower half. On the GBA games you're drawn over everything,
  as the game's own Fly bird is.
- Wilds of Hoenn has no flying art for a few Pokémon and normally swaps in a
  Pidgeot for them; Flight shows that Pokémon's own art from the next source
  instead.
- **Before you take Free Roam out**, or turn `OPEN LAND` off, save on ordinary ground: a
  town, a route. A game saved on a roof, a rock, a clifftop or the new land has you in that
  very place, and without the mod you could be stuck there, or the save might not open.
- Without a bicycle of your own, landing on Cycling Road leaves you on foot.
- **Goldenrod's Radio Tower** (Gold / Silver / Crystal, 1.2.0): the top of
  its tall left section can be landed on, as a roof of its own. You can't
  walk from it onto the roof of the building beside it. Its shorter right
  section stays off (but not in Papermon's 3D, where it has a roof of its own).

## Credits

**Contributors**

- **Theeohn**: author.
- **Claude** (Anthropic): co-developer.

**With thanks to**

- **[QoL Comp](https://github.com/Theeohn/QoL-Comp)** (Theeohn, MIT):
  Field moves are its FIELD MOVES, brought into Free Roam.

- **absol89**: [DramaticShapeVoxelMod](https://github.com/absol89/DramaticShapeVoxelMod)
  and [Gen2Recomped-DramaticShapes](https://github.com/absol89/Gen2Recomped-DramaticShapes).
  Their free-walk movement is what Claude studied to work out how to make
  Free Roam work on Gen 3.
- **Wooble** ([Vivid Worlds OG](https://github.com/poooooby/vivid-worlds-og),
  [Wilds of Hoenn](https://github.com/poooooby/wilds-of-hoenn)) and
  **goldenroddeptstore** ([Untamed Tohjo](https://github.com/goldenroddeptstore/untamed-tohjo),
  [Untamed Advanced](https://github.com/goldenroddeptstore/Untamed-Advanced)):
  the follower mods the free follower was built and tested against.
- **shanehudson** ([Free Fly and Wild Skies](https://github.com/shanehudson-gen1recomp-mods/monorepo)):
  Flight is rebuilt from scratch for Free Roam, using Free Fly as its
  reference: choosing FLY to ride your Pokémon into the air, B to land,
  followers waiting out the flight, and
  the game's own badge and outdoor checks.
- **Wooble**: [Wilds of Hoenn](https://github.com/poooooby/wilds-of-hoenn)
  (Flight draws the Pokémon you ride through its own Fly Mount, renderer
  and rider seats), [Vivid Worlds OG](https://github.com/poooooby/vivid-worlds-og)
  (through its own renderer), and
  [National Dex (Gen 3)](https://github.com/poooooby/national_dex_gen3),
  [g9 battle sprites](https://github.com/poooooby/g9-battle-sprites-gen3) and
  [WoobleView](https://github.com/poooooby/gen3-hd-sprites), which Flight was
  checked against.
- **goldenroddeptstore**: [Untamed Tohjo](https://github.com/goldenroddeptstore/untamed-tohjo)
  (Flight reads its GBC atlas and palettes from its own folder) and
  [Untamed Advanced](https://github.com/goldenroddeptstore/Untamed-Advanced)
  (drawn through its own sprite code).
- **Wooble**: the size checks' national Pokédex heights (1–1,034) come
  from [National Dex (Gen 3)](https://github.com/poooooby/national_dex_gen3)'s
  `data/art_heights.lua` (MIT; PokeAPI data), copied into
  `lib/ride_data.lua`. Its first 386 agree with
  [pret/pokeemerald](https://github.com/pret/pokeemerald)'s.
- **ElvieBlooms**: [Emerald Lens](https://github.com/ElvieBlooms/emerald_lens),
  whose player looks ride along.
- **goofwear**: [GameShark Compatibility](https://github.com/goofwear/gameshark),
  whose WALL WALK cheat lets you land anywhere.
- **Theeohn**: [QoL Comp](https://github.com/Theeohn/QoL-Comp), whose FLY rows
  for Pokémon that don't know the move take off too.
- **Nexhas28**: [Papermon](https://github.com/Nexhas28/papermon), whose 3D
  field flights and roofs stand up in. Free Roam works with it as it runs and
  contains none of its code.
- **AverageConsumer**: [Kanto Gear](https://github.com/AverageConsumer/kanto-gear)
  (MIT), whose Silph Store takes the Flight app.
- **pret**: the [pokeruby](https://github.com/pret/pokeruby),
  [pokeemerald](https://github.com/pret/pokeemerald) and
  [pokefirered](https://github.com/pret/pokefirered) disassemblies, from
  which the GBA games' roof and rock tile lists (`lib/perch_gba.lua`) were
  read, and [pokered](https://github.com/pret/pokered) and
  [pokecrystal](https://github.com/pret/pokecrystal), against which the
  Gen 1 and Gen 2 roof and rock rules were checked.
- **The art you see on the Pokémon you ride belongs to its artists.** Free
  Roam ships none of it; it is drawn by, or read from, the mods above:
  HG/SS / PokeMMO overworld sprites by many artists (see Wilds of Hoenn's and
  Vivid Worlds OG's `THIRD_PARTY_NOTICES.md`); PMD sprites from
  [PMDCollab/SpriteCollab](https://github.com/PMDCollab/SpriteCollab)
  (CC BY-NC 4.0, per-species artists in Wilds of Hoenn's
  `assets/pmd/CREDITS.txt`); Untamed Tohjo's GBC sprites by MegamanOmega,
  FrenchOrange, ShockSlayer and the Crystal Clear team; Untamed Advanced's
  sprites by the [pokeemerald-expansion](https://github.com/rh-hideout/pokeemerald-expansion)
  (RHH) sprite artists.
- Built for the Pokémon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC
  (https://github.com/bryanthaboi/gen1recomp).

## License

MIT (see `LICENSE`). Copies released before this change were under GPL-3.0.
