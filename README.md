# Free Roam

Walk, run, cycle and surf in any direction on the normal overhead map, instead
of one tile at a time. Works on **Gen 1, Gen 2 and Gen 3**. The camera and view are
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

## Install

**Easiest:** in the game's launcher, use **Import mod .zip** (or just drag
`Free-Roam-0.6.0.zip` onto the game window). Works the same on Windows, Mac
and Linux.

**Manually:** unzip `Free-Roam-0.6.0.zip` into a `Free-Roam` folder inside the
game's `mods` folder:

| OS | Mods folder |
| --- | --- |
| Windows | `%APPDATA%\LOVE\pokemon-love2d\mods\Free-Roam` |
| macOS | `~/Library/Application Support/LOVE/pokemon-love2d/mods/Free-Roam` |
| Linux | `~/.local/share/love/pokemon-love2d/mods/Free-Roam` |

(Portable installs keep `mods` in the game's own folder instead.)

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

`FREE ROAM`, `STICK 360` and `KEY DIAGONALS` start ON; `TOUCHPAD` starts on
DEFAULT; `TRUE PACE` starts OFF; `FOLLOWER` starts on FREE. Menus and everything else still read the d-pad the normal way.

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
  follower is really walking, not just one of the four directions. PMD walk
  animations are slowed or sped up to match the follower's real speed.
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

## Things to know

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
  free walk the same way they work with the normal one.
- Talking to your follower (Yellow's Pikachu, a follower mod's companion)
  works when it stands on the tile you are facing, the same as before.
- If anything looks wrong with a follower, set `FOLLOWER` to GRID. It goes
  back to stepping tile by tile on the next frame.
- If anything looks wrong, set `FREE ROAM` to OFF. The normal walk returns on
  the next frame.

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
- Built for the Pokémon Gen 1 Recompilation Project by BOIS CLUB GAMES, LLC
  (https://github.com/bryanthaboi/gen1recomp).

## License

GPL-3.0 (see `LICENSE`), matching the project it builds on.
