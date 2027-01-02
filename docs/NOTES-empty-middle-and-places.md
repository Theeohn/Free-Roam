# Notes: an empty middle, and places seen from outside

For whoever brings these two ideas from Black and White (1.9.91) to the Gen 1, 2 and 3 games. Theeohn
asked for this note on 2027-01-01. Nothing of it is built for those games yet, but for one piece: the
mountains between Johto and Kanto.

## The two ideas

1. **The empty middle can be flown over and landed on.** Where the region's map has a hole that no
   town or route covers, the mod puts land there, out of the game's own grass, trees, cliffs and water.
   A flight goes straight across, comes down on it, and the player walks about on it. Its water is
   surfed on (landed on, or entered with A at a bank), with no wild Pokemon there.
2. **A place with a map of its own is seen from outside, where it belongs.** A city, a bridge, a forest
   behind a gate: the region shows it, and from inside it the region is seen. A flight crosses over with
   **no fade**: "why a fade? Just, keep it looking normal." No fade is needed when both sides show the
   same picture at the line.

## Theeohn's rules that go with them

- Land there comes from the game's own art. No hedges to land on, no treetops, no window sills.
- Lakes and cliff edges must look like the game's own: straight and 45 degree lines, the game's own bank.
  No zigzag, no blue teeth, no black gaps.
- The Story-progress block holds there too. Walking off the new land into what the story keeps closed
  is stopped at the edge, like in the air.
- A save made there keeps the player there.
- Seen from above, a tower needs a roof and something behind it: no black.

## How Black and White do it

| What | Where |
| --- | --- |
| The shape of the land (levels, one number for each corner of a tile, kinds of ground) | `lib/unova.lua` (made by a program: don't edit by hand) |
| Building it from the game's own materials, a few cells a frame, before they come into sight | `lib/scenery_bw.lua`: `build`, `M.frame` |
| Which place lies where (offset, turn, height, box) | `lib/scenery_bw.lua`: the table `C` |
| Showing a place from outside, and the land from inside | `shown`, `around` |
| Handing a flight from one map to the other | `M.portal`, `M.near`, `M.wall` |
| Castelia's roofs and second row | `lib/castelia_bw.lua` |
| What can be stood on | `lib/surface_bw.lua` |
| Surfing its water, banks, walking between it and the game's ground | `lib/gen5.lua`: `A.dive`, `A.across`, `A.into`, `A.onto` |

The order that worked:

1. Lay every outdoor map out at its true offset and look at the picture: what is empty, what overlaps.
2. Paint the idea over the holes as levels (sea, low ground, hills), then smooth it.
3. Fit every edge to the height the game has there. Water first: each lake gets one height, and only lakes
   of our own may put water on our tiles. (Otherwise a lake floods the land beside it.)
4. Draw level ground, and one bank profile along each line, measured on the game's own banks.
5. Look at about 60 places up close, edges first. That is where everything went wrong at first.

## What is different in the older games

- **They are made of tiles, not models.** New land is a new map (or border blocks) of the game's own
  blocks, joined by the engine's connections. `lib/clifftop_gsc.lua` already does exactly this between
  Johto and Kanto: start from there. Gen 3's blocks are metatiles with a behavior and an elevation.
- **Gen 1 and 2**: a map sees only its four neighbors. A hole needs a map of its own, joined to each map
  around it. (Check how large the engine lets a map be: one hole may need several.)
- **No depth**, so "seen from outside" means the place's own blocks drawn past the edge of the map. Most
  towns already connect with no gate. What is left are the places behind a gatehouse (Saffron, flown since
  1.6.0; Viridian and Ilex Forest; the Safari Zones) and islands and caves with open sky.
- Landing, walking, saving and the story block there need nothing new: `lib/story.lua`, `Arm.ahead` and the
  perches read any map's own tiles.
- **Papermon** (Crystal, FireRed, LeafGreen in 3D) draws from the maps: look at the new land in it too.
- The achievement The Forbidden Zone counts land of our own as out of bounds in Black
  and White. Decide that for the older games before building.

## FireRed and LeafGreen, done in 1.9.91: what to take over for the others

- **The plan came from HeartGold's Kanto**, pinned town by town to where FireRed has the same town. So the two
  look like one country. For Red, Blue, Yellow, Gold, Silver and Crystal: start from the same plan.
- **The land is some 160 maps** of at most 96 by 90 tiles, cut out of one big picture, given to the engine with
  `content.maps:register` before the game starts, joined on all sides. The engine makes an odd map one tile larger:
  lay the plan out with the even size. A map along whose edge several others lie needs the strict
  `Connections.incoming` in `lib/openland_frlg.lua`.
- **A refusal is quiet**: `register` gives back nil and a reason (`kind` and `environment` are not for mods to say).
- **WoobleSpawns needs a `mapGroup` and `mapNum` of its own for each map**, and goes by words in a map's name
  for what lives there (MT_MOON, WOODS, DESERT).
- **Mt. Moon is a tall peak in every game**, and the mountains rise a ledge at a time, with room between: no walls of rock,
  and not too many lines either.
- **Coasts are uneven, islands round, with a beach on one side.** Nothing square.
- **The harbor of Vermilion stays open**, its water well clear of the pier to the south and east.
- **The west is the mountains before Johto**, with no way over. The east is the ocean.
- **The edge is a bank of fog**, two tiles in (`lib/border.lua`), and never clears.
- **Trees stand two by two**: cut the picture on even tiles.
