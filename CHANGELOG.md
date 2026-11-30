# Changelog

Format: [keep a changelog](https://keepachangelog.com/en/1.1.0/).
Version headings match `manifest.json`'s `version`.

## [0.5.24] - 2026-11-29

### Fixed
- **A follower Pokémon walks smoothly behind you** instead of in a
  stop-start, step-by-step gait, and **no longer jumps or lunges** when you
  turn. This covers Yellow's Pikachu, Gold/Silver/Crystal's follower, and a
  follower mod's companion (Wilds of Hoenn, Vivid Worlds OG), with PMD or
  HG/SS art, on all 11 games.
  - **Stop-start:** a follower trails one tile behind and takes one grid
    step each time you enter a new tile. At its normal pace on a TRUE PACE
    walk it covered its tile and then stood waiting for you, and follower
    mods that animate the walk restarted the walk cycle every tile. Now each
    step is timed from how you are actually moving, so it lands as you move
    on: straight, on keyboard diagonals, at any stick angle (where it walks
    at your average pace instead of rushing each uneven tile), walking or
    running.
  - **Turning back and forth (the jump):** reverse into your follower and the
    tile you just left is on the far side of you, so the game sent the
    follower straight through you to it and back again. On Emerald and the
    other GBA games it covered that ground at double speed, so running and
    turning back and forth it zipped from side to side and you seemed to be
    shoved past it. Now a step back through you is held, and one already
    under way when you turn is turned around from where the follower
    stands: it waits while you cross over it, then follows on the new side.
    If you stop right on top of it, it steps off you after a moment, as the
    game always does.
  - **Lunges on the GBA games:** their follower walks straight to its goal,
    up to two tiles at once in half the time. Every step is now timed by the
    ground it really covers, at your pace.
  - **Facing** (Gold/Silver/Crystal and the GBA games): cutting corners, the
    follower's facing flipped between sideways and up/down every tile, and
    a follower mod that spaces its art out behind the follower by facing
    swung that art from side to side. Its facing now points the way it is
    really heading and only turns when that way does. (Red, Blue and Yellow
    steer the step by the follower's facing, so it is left to the game
    there.)
  - On Gen 1 the follower's legs slow to match a longer step, as in 0.5.21.
  - Free Roam never moves you, and never moves the follower to a tile the
    game did not send it to.

### Changed
- **TRUE PACE:** walking takes 27 frames a tile (was 26) and running 12
  (was 13). Walking is the game's pace times 16/27, running times 2/3. Both
  are whole numbers of frames a tile, and the whole-pixel steps the game and
  other mods read are unchanged: 0 or 1 pixel a frame walking, 1 or 2
  running.

### Development
- `tests/follow2.lua`, `tests/turns2.lua` and `tests/turns3.lua`: the
  engine's own Gen 2 and Gen 3 followers behind the free walk, scoring
  stops, speed wobble, single-frame jumps and crossings through the player
  across straight, diagonal, every-angle, curving and back-and-forth paths,
  walking and running.

## [0.5.23] - 2026-11-29

### Changed
- **TRUE PACE is slower.** Walking now takes 26 frames a tile instead of 24,
  and running (Gen 3's running shoes, or any on-foot pace faster than the
  walk, such as a run-button mod) takes 13 instead of 12. Both are the game's
  own pace times 8/13.
  - Both are whole numbers of frames a tile, so every step lands on the same
    frame, and the pixel pattern repeats on a steady 13-frame beat.
  - The whole-pixel position the game and other mods read still moves 0 or
    1 pixel a frame walking and 1 or 2 running, the same steps as before,
    and the smooth scroll carries the fraction as it always has.
  - The factor is applied to the game's own step length for that step, so
    a speed mod's pace is slowed from where that mod put it.
- **A follower Pokémon keeps its own pace under TRUE PACE** (Yellow's
  Pikachu, Gold/Silver/Crystal's follower, or a follower mod such as Vivid
  Worlds OG or Wilds of Hoenn). A follower walks the grid one tile per tile
  you enter. When you cut a corner it covers more ground than you do, so a
  slowed follower fell behind and caught up in jerks; at its normal pace it
  keeps up. Walking in a straight line it may finish a tile a moment before
  you and wait. This reverses the follower half of 0.5.21: Free Roam no
  longer touches the follower at all, and the follower's legs are its own
  again on Gen 1.

### Development
- `tests/cadence.lua` (frames per tile and the pixel step pattern) and
  `tests/gen2walk.lua` (the real Gen 2 arm walking a stub map) added.
  With TRUE PACE off, every comparison matches 0.5.22 exactly.

## [0.5.22] - 2026-11-29

A review and performance pass. Movement is unchanged on all 11 games: the
heading, facing, pace, TRUE PACE rhythm, collision, slide, stepper,
smooth-scroll shift and sprite placement produce exactly the same results
as 0.5.21. That was checked against 0.5.21 output, case by case (see
`tests/`, source zip only).

### Fixed
- A failed install could no longer report itself. The install error
  messages called the mod log as a function, but the loader's log is a
  table of methods (info / warn / error), so the error handler itself
  errored. Instead of standing down cleanly with the real reason, the
  whole mod failed with "attempt to call a table value". Failures are now
  logged as warnings with their real cause, and the touch and smooth-scroll
  installs still go ahead.
- The generation is taken from the boot's own stamp (`mod.generation`),
  with GameVersion as a fallback, the same way other mods read it. In a
  game the two always agree, so nothing changes in play; headless tools
  now see the right arm on Gold, Silver, Crystal and the GBA games too.

### Changed
- Much less garbage while you walk, for smoother play on low-end devices,
  phones and handhelds. The per-frame parts of the walk no longer build
  new tables or functions every frame: the smooth scroll's player split
  and blit, Gen 2's sub-pixel world draw, the TRUE PACE follower step, the
  heading read, the held player, sprite and surf-blob draws on Gen 1 and
  Gen 3, the slide's wall check, and the touch pad's eight directions.
  Measured with `collectgarbage("count")`, the smooth scroll pass went from
  about 1.9 KB a frame to none, Gen 2's world draw from 650 bytes to none,
  and the follower step from 180 bytes to none.
- Failures that were quietly dropped are now logged once each: the smooth
  scroll's merge, a WoobleView tag, the map-seam ride, Gen 1's forced-cell
  check, Gen 2's step permission, warp cooldown and leaving the water, and
  touch tracking. An option that cannot be read falls back to its default
  and says so. Play carries on exactly as before.
- Kept as they were, on purpose. The love.graphics.draw stand-in used for
  WoobleView is still a fresh one per capture, because WoobleView and
  other mods swap that function in and out. Gen 3's input proxies are
  unchanged. A world draw made from inside a world draw (a mirror or
  overlay mod) still chains exactly as in 0.5.21.

### Development
- `.luacheckrc` (LuaJIT 2.1 profile); `luacheck .` reports no warnings.
- `tests/` in the source zip: a boot check on all three generations, the
  0.5.21 comparison dumps (core, touch, smooth scroll, the Gen 2 draw), an
  allocation bench, and a boot alongside other mods. Run them from a
  gen1recomp checkout with the mod at mods/Free-Roam.

## [0.5.21] - 2026-11-26

### Added
- **TRUE PACE now slows a follower Pokémon to match** (Yellow's Pikachu,
  or a follower mod such as Vivid Worlds OG or Wilds of Hoenn). Every generation's
  follower walks each tile over the player's step length, so with TRUE
  PACE on it takes 24 frames a tile (12 behind the running shoes, and half
  that while catching up) instead of stepping at the normal speed and then
  waiting for you. It is only handed the slower length for its own update;
  your own step length is put straight back, and the follower's position is
  never touched. On Gen 1 its legs are slowed to match, the same as yours.

## [0.5.2] - 2026-11-26

### Added
- **TRUE PACE option** (OFF / ON, starts OFF). ON slows walking and running
  to two thirds of the game's own pace, on all 11 games: a tile takes 24
  frames walking instead of 16, and 12 with Gen 3's running shoes instead
  of 8. The bicycle, surfing and diving keep their normal speed.
- Why two thirds rather than a round percentage: it is the slowdown that
  keeps every on-foot speed on a short, exact pixel rhythm (walking moves
  1, 1, 0 pixels over each three frames; running 1, 1, 2), and every tile
  takes the same whole number of frames. So each step's landing (grass,
  encounters, step events) falls at the same point every time, and nothing
  drawn at whole pixels picks up an uneven shimmer.
- The walk animation slows with the body on Gen 1 and Gen 2, whose leg
  cycle runs on a per-frame clock, so the legs never pump faster than the
  player moves. Gen 3's legs already follow distance walked.
- Adding two thirds frame after frame drifts a hair short of a whole
  number in floating point, which would let a tile line or a leg tick slip
  a frame late now and then. Values within that rounding dust of a whole
  number are snapped back onto it, so the rhythm stays exact.

## [0.5.1] - 2026-11-26

### Fixed
- **Emerald (any Gen 3 game) with WoobleView: NPCs, overworld Pokémon and
  followers vibrating on diagonals, and the follower losing its shape.**
  WoobleView draws those sprites itself, at screen resolution, when the
  world is put on screen, and places them from where the world is drawn.
  Free Roam's smooth scroll moved the world but not their starting point, so
  they wobbled against the ground by up to a pixel; and its split of the
  frame around the player hid every sprite drawn after the player from
  WoobleView (that was the follower's broken shape when walking up). With
  WoobleView drawing the field, Free Roam now leaves the frame whole, moves
  WoobleView's sprites with the world, and keeps the player still by handing
  its sprite to WoobleView too, nudged back by the same amount. Without
  WoobleView nothing changes.
- The smooth scroll now stays the last word on where the world is drawn even
  when another mod wraps the same step after it, and never moves anything
  twice.

## [0.5] - 2026-11-25

### Added
- **TOUCHPAD option** (DEFAULT / DIAGONAL / 360) for the on-screen d-pad on
  phones and tablets. DIAGONAL turns your thumb's angle into eight
  directions; 360 walks exactly where your thumb points. DEFAULT is the
  game's own four directions.
- **Free surfing on all three generations.** On the water you move in any
  direction at Surf's own speed, with the same 8-way keys and 360° stick as
  on land. Stepping onto dry land ends the surf the way the game does
  (Gen 3's hop included).

### Fixed
- **Gen 3: NPCs, overworld Pokémon and grass jittering on diagonals.** The
  smooth scroll now moves the world in whole screen pixels, so sprites no
  longer shimmer against the steady player. The player is also held still
  when the game draws it through its fallback sprite path, with the surf bob,
  or under the surf blob, and on weather frames that recolour the screen.
- **Leaving a town for a route snapped the player onto a grid line.** At a
  map edge the player now carries on along the exact line they were walking
  (all 11 games). Doors and other warps are unchanged.

### Changed
- **Ice, currents, spinner arrows, slides, waterfalls and whirlpools** are
  entered through the game's own tile step on every game: the free walk
  treats them as a wall until you push straight in, lines you up with the
  tile, and hands over. The game then runs them tile by tile exactly as
  normal, so puzzles and story routes can't be broken.
- Engine steps that start from a push (forced tiles, Gen 3 ledges and the
  surf hop, map edges) begin from where you stand, not from the tile's edge.

## [0.4.4] - 2026-11-25

First public release.
