# Changelog

The version you have installed is shown in chat when you join a game, and
any time with `/version`. Older releases: https://github.com/lioilsources/DoggioWars/releases

## v2.6.0

- Multiplayer: red and blue teams (joining puts you in the smaller one),
  no friendly fire (`dw_friendly_fire`), teammates shown with name and
  distance and on the map, kills credited to the shooter.
- Meeting people: `/who`, `/fly <teammate>`, quick messages `/q` (buttons,
  shown to each player in their own language).
- Capture the Flag (`/ctf start`, `/ctf rules`): each team's flag sits in
  a vault inside its island, bring the enemy flag to your pad, carriers are
  slower and cannot boost, a submarine hands the flag to a teammate's
  fighter, wave respawn at base, 15 minutes or 3 flags, scoring. Every
  match uses the next pair of islands. Optional auto-start on a server.
- Fortifications built from the submarine with the place button (`/build`):
  armor plate, shield generator, balloon mine, flak turret, paid with team
  scrap.
- Bullets check hits along their whole path, so fast targets are no longer
  skipped between server steps.
- `host.sh` runs a dedicated server; `MULTIPLAYER.md` explains LAN and
  internet hosting. Optional `dw_stats` mod reports results to Supabase and
  Discord.
- Touch: the hotbar is visible again so a slot tap switches fighter and
  submarine (the v2.5.2 hint promised it, but the hotbar was hidden).

## v2.5.2

- Touchscreen (Android): the game switches Luanti to *Buttons with
  crosshair* — hold the dig button to shoot, the place button boosts, and
  both aim at the crosshair instead of at your finger.
- Touch players get a touch controls hint on join instead of the gamepad one.

## v2.5.1

- Fixed a crash on Android right after spawning
  (`Invalid vector coordinate y (value is nil)` in `hud_add`).
- The game shows its version and what's new when you join; `/version`.

## v2.5.0

- Music: every island biome has its own theme that crossfades in as you
  approach; creatures carry their own looped sounds.
- Shot sound, and impacts that sound different by material (stone, sand,
  dirt, wood, leaves, ice, crystal, magma, metal), plus a crash explosion.
- Shots bore tunnels through islands; a headlight lights the way (`/headlight`).
- Creatures are twice as big, more of them live on each island, and they no
  longer fly through the terrain.
- R1/L1 (Xbox RB/LB, mouse wheel) switch between fighter and submarine.
- `/music on|off`; music and creature volume in Settings.
