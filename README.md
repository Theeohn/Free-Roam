# Free Roam

Walk, run, cycle and surf in any direction on the normal overhead map, instead
of one tile at a time, and (new in 1.0.0) **fly**: ride the Pokémon you choose
for FLY over the overworld, off the grid, and land wherever you could walk.
Works on **Gen 1, Gen 2 and Gen 3**, all 11 games. The camera and view are
unchanged: same flat 2D overworld, just no longer locked to the grid.

- **Keys / d-pad:** eight directions. Hold two together for a true 45° diagonal.
- **Left stick:** a full 360°.
- **Phone touch d-pad:** eight directions or a full 360° (see `TOUCHPAD`).
- **Constant speed:** the stick sets the direction, not the speed.
- **Bike, running shoes and Surf:** work at their usual speed, and so do other
  mods that change walking speed.
- **Your follower Pokémon walks free too:** it follows the exact path you
  walked, at your speed, one tile behind, in any direction and around any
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

## Install

**Easiest:** in the game's launcher, use **Import mod .zip** (or just drag
`Free-Roam-1.2.0.zip` onto the game window). Works the same on Windows, Mac
and Linux.

**Manually:** unzip `Free-Roam-1.2.0.zip` into a `Free-Roam` folder inside the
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

Supports Red/Blue/Yellow, Gold/Silver/Crystal, and
Ruby/Sapphire/Emerald/FireRed/LeafGreen.

## Options

In the Mod Manager (`F10`) → **Free Roam** → **OPTIONS**.

| Option | Values | What it does |
| --- | --- | --- |
| `FREE ROAM` | ON / OFF | Turns the mod on or off. OFF gives you the normal grid walk back on the next frame, without restarting. |
| `STICK 360` | ON / OFF | ON: the left stick moves you in any direction. OFF: the stick acts like a d-pad (eight directions, or four with KEY DIAGONALS off). |
| `KEY DIAGONALS` | ON / OFF | ON: holding two directions on the keys or d-pad walks a true diagonal. OFF: keys and d-pad go four ways only, but you still move freely between tiles rather than snapping to the grid. |
| `TOUCHPAD` | DEFAULT / DIAGONAL / 360 | The on-screen d-pad on phones and tablets. DEFAULT: the game's own four directions. DIAGONAL: your thumb's angle picks one of eight directions. 360: you walk exactly where your thumb points, like a stick. Speed never depends on how far you push. |
| `TRUE PACE` | OFF / ON | ON: walking and running are slower than the game's own pace (a tile takes 27 frames walking instead of 16, and 12 running instead of 8). The bicycle and surfing keep their normal speed. |
| `FOLLOWER` | FREE / GRID | FREE: a follower Pokémon walks your real path off the grid, in any direction. GRID: it steps tile by tile behind you, as in 0.5.24. |
| `FLIGHT` | ON / OFF | ON: FLY from the party menu asks FLIGHT (fly freely over the overworld, see [Flight](#flight)) or MAP (the game's own FLY). OFF: FLY is the game's own town map, as always, and none of Flight's features run. |
| `SURF RIDE` | ON / OFF | ON: while surfing, the Pokémon you surf on is drawn under you (see [Surf ride](#surf-ride)). OFF: the game's own surf sprite, as always. |

`FREE ROAM`, `STICK 360` and `KEY DIAGONALS` start ON; `TOUCHPAD` starts on
360; `TRUE PACE` starts OFF; `FOLLOWER` starts on FREE; `FLIGHT` and
`SURF RIDE` start ON. Menus and everything else still read the d-pad the normal way.

## How it works

The game still runs on its tile grid. The mod moves the player smoothly between
tiles and keeps track of which tile they're standing on, so the game's own rules
still handle everything tied to tiles: walls, grass, encounters, warps, ledges,
boulders, trainers, scripts and cutscenes. When you brush against a wall you
slide along it instead of stopping dead. Each generation has its own movement
code, so the mod hooks into the right one for the game you're playing.

Surfing works the same way: on the water you move freely at Surf's own speed,
and touching dry land steps you off as usual.

### Followers

A follower Pokémon walks the path you really walked. The mod keeps a short
trail of where you have been and keeps the follower on it, one tile of path
behind you. When the trail gets longer, the follower moves along it by the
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
also handed back when `FOLLOWER` is set to GRID or `FREE ROAM` is OFF.

On diagonals the screen scrolls smoothly, the player sprite stays steady, and
the walk animation is slowed slightly so it matches the actual speed. Walking
from a town onto a route (or any other map edge) keeps you exactly where you
were walking, rather than putting you back on a tile line.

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

Speed is constant whatever way you fly: about 15% slower than the bicycle (1.69 pixels a frame, a tile every 9½ frames), and quicker with A held.

**Taking off.** The same checks as the game's own FLY, run by the game's own
code: the badge FLY needs in that game (for example the Thunder Badge on
Red/Blue/Yellow and FireRed/LeafGreen, the Storm Badge on
Gold/Silver/Crystal), and you must be outdoors. You get off your bicycle to
fly, and while surfing you take off straight from the back of the Pokémon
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
- Choose FLY to take off again, or MAP to fly to a town.
- Nothing on the ground reaches you up there: no trainers, no wild battles,
  no talking to people below. Your follower waits out of sight until you're
  back on the ground.
- **Saving on a roof or a rock** records you on the nearest real ground
  (up to 24 tiles away) that the game itself lets you stand on, even with
  GameShark's WALL WALK on. So a save is always one the game can load as
  normal, even if you later remove Free Roam.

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
you sitting on its back. The shadow sits a little way up the tile you're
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
| Every game, otherwise | The Pokémon's own party icon, as the game draws it |

So all three styles of overworld art, GBC, HG/SS and PMD, are covered. The
party icon goes through the game's own icon code, so sprite mods that change
or add icons, such as **g9 battle sprites** and dex mods like **National Dex
(Gen 3)**, show up here too. A Pokémon a dex mod adds flies with whichever of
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
  (Wilds of Hoenn, Untamed Advanced, Vivid Worlds OG, Untamed Tohjo, else its
  party icon, so g9 battle sprites, dex mods and WoobleView all carry
  through), walking its follower mod's own walk animation, and bobbing with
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

**For mod authors.** `exports.flight` has `airborne()`, `phase()`,
`mount()` (species, art source and style), `altitude()` and `perch()`
(`"roof"`, `"rock"` or nil), and
`exports.isFlying()` answers the same question under Free Fly's name. The
events `mod.Free-Roam.flight_takeoff { species, level, art }` and
`mod.Free-Roam.flight_landed { reason, x, y, species, perch }` mark each
flight, and `mod.Free-Roam.flight_perch_left { reason }` the end of a stay
on a roof or rock;
`reason` is `landed`, `perched`, `fly` (the game's own Fly took over),
`warp`, `failed`, or the engine event that ended it.

## Achievements

New in 1.2.0. With **Recomp Achievements**
([ElvieBlooms/recomp_achievements](https://github.com/ElvieBlooms/recomp_achievements))
installed too, Free Roam adds 16 achievements of its own, in their own
**FREE ROAM** tab of the TROPHIES menu. Without Recomp Achievements nothing
changes: Free Roam doesn't need it.

| Achievement | What to do | Games |
| --- | --- | --- |
| **Absolute Peak** | Land on the tallest building: Silph Co. Tower (Red / Blue / Yellow: its roof; FireRed / LeafGreen: its glass dome only), Goldenrod Radio Tower (its tall left section), Devon Corp Tower (its raised centre only) | all |
| **Get Down From There!** | Land on a building's rooftop | all |
| **Rooftop Regular** | Land on 25 different roofs in one game | all |
| **Masked Menace** | Land on 50 different roofs in one game | all |
| **Fine, Stay Up There** | Save on a roof or rock | all |
| **Splashdown** | Land on open water from a flight and surf on your Pokémon's back | all |
| **Nice View Up Here** | Fly for 5 minutes without landing once | all |
| **Tourist Trap** | Fly over the Safari Zone without landing (60 cells of it, one flight) | the GBA games |
| **Town Map Tourist** | Fly to every town using the MAP flight | all |
| **Sightseer** | Fly around in every town in one region, in FLIGHT | all |
| **They Can Fly Now?** | Fly around in FLIGHT on a Pokémon that can't normally learn Fly | all |
| **They Can Swim Now?** | Surf around on a Pokémon that can't normally learn Surf | all |
| **Slow and Steady** | Play for 10 minutes with TRUE PACE on | all |
| **Perfect Balance** | Walk along 10 of the four-stone buoys in the water in one stay | Gold / Silver / Crystal |
| **Aura Farming** | Land on a single rock with nothing but water around it | Gold / Silver / Crystal, Ruby / Sapphire / Emerald |
| **The Forbidden Zone** | Fly over, and surf in, an area normal play can't reach (any two places, any time apart) | all |

How each is judged:

- **Absolute Peak** counts these cells only: Saffron City 16-23 x 10-11 (Red /
  Blue / Yellow), Goldenrod City 4-5 x 4 (Gold / Silver / Crystal), Saffron
  City 32-34 x 17-20 (FireRed / LeafGreen) and Rustboro City 10-13 x 7-9
  (Ruby / Sapphire / Emerald). The sides of Silph Co. (FireRed / LeafGreen)
  and Devon Corp are still roofs to land on; they just aren't the peak. The
  row above Silph Co.'s dome is the street behind the building, so it's
  ground, not roof. Landing on the peak counts, and so does walking onto it
  along the roof (from Silph Co.'s side onto its dome, say).
- **Different roofs** are told apart by the whole roof: landing twice on one
  building counts once, wherever on it you land. The roofs you've landed on
  are kept in your save. Fortree City's palm trees can be landed on, but
  they're trees, not rooftops, so they don't count.
- **Town Map Tourist** counts the towns the game's own FLY takes you to (MAP
  at the FLIGHT / MAP question, or FLY in the air), never a Teleport, a walk
  or a warp: Kanto's 11 on Red / Blue / Yellow (Indigo Plateau included),
  Johto's 10 and Kanto's 10 on Gold / Silver / Crystal, Kanto's 11 and the
  seven Sevii Islands on FireRed / LeafGreen, Hoenn's 16 on Ruby / Sapphire
  / Emerald. **Sightseer** counts the same towns flown over in FLIGHT, and
  one whole region is enough (Johto or Kanto; Kanto or the Sevii Islands).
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
  water on every side. Red / Blue / Yellow and FireRed / LeafGreen have no
  rock you can land on out at sea (their sea rocks are the pointed kind), so
  it isn't on their lists.
- **The Forbidden Zone**: out of bounds is ground or water on the map you're
  on that can't be reached on foot, by Surf, by Cut or down a ledge from
  where play enters the map (its warps and its connected edges). Both
  halves are kept in your save, so they can come any time apart.

Achievement records are kept by Recomp Achievements under the provider id
`free-roam`. Free Roam keeps the roofs and towns it has counted in its own
save data, so they rewind and travel with your save.

## Things to know

- The **smooth scroll** holds the player steady by drawing the frame in
  layers. Anything that needs the whole frame mid-draw (the GBA games'
  weather tint, lightning flash, orb glow, mosaic, battle transition and door
  wipe, or a mod's screen effect) gets it whole: that frame is simply drawn
  without the sub-pixel hold.
- On Gen 3, the **bicycle** still moves a tile at a time (any direction still
  works, as a zig-zag), because its Mach and Acro handling is the game's own.
  Walking, running, surfing and diving are fully free.
- **Ice, currents, spinner arrows, slides, waterfalls and whirlpools** keep the
  game's own tile-by-tile movement, so puzzles and story routes work exactly as
  intended. They act like a wall until you push straight into one; you are
  then lined up with the tile and the game takes over until you step off.
  Cycling Road's downhill slope also stays as normal.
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
- If anything looks wrong with a follower, set `FOLLOWER` to GRID. It goes
  back to stepping tile by tile on the next frame.
- If anything looks wrong, set `FREE ROAM` to OFF. The normal walk returns on
  the next frame.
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
- On a roof or rock with no real ground within 24 tiles (a rock far out at
  sea), the save doesn't happen. Red/Blue/Yellow's save menu still shows its
  "saved" message then, so fly closer to land first.
- Landing on Cycling Road doesn't put you on your bicycle.
- Flight was built and tested headlessly against the engine's own code and
  the companion mods listed here, but has not yet been play-tested on a real
  game. Reports are welcome.
- **Goldenrod's Radio Tower** (Gold / Silver / Crystal, 1.2.0): the top of
  its tall left section can be landed on, as a roof of its own. You can't
  walk from it onto the roof of the building beside it. Its shorter right
  section stays off.

## Credits

**Contributors**

- **Theeohn**: author.
- **Claude** (Anthropic): co-developer.

**With thanks to**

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
- **ElvieBlooms**: [Emerald Lens](https://github.com/ElvieBlooms/emerald_lens),
  whose player looks ride along.
- **goofwear**: [GameShark Compatibility](https://github.com/goofwear/gameshark),
  whose WALL WALK cheat lets you land anywhere.
- **Theeohn**: [QoL Comp](https://github.com/Theeohn/QoL-Comp), whose FLY rows
  for Pokémon that don't know the move take off too.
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

GPL-3.0 (see `LICENSE`), matching the project it builds on.
