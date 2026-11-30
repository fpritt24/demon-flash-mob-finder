# Demon Flash Mob Finder

A RuneScape 3 plugin that tracks **Demon Flash Mobs** across every world. It shows what the flash mob on your
world is doing right now, shares that with everyone else running the plugin, and lists active flash mobs on all
other worlds so you can hop straight to one that is ready to fight. It also tracks your own kills, the loot they
drop, and pooled **title scroll** drop rates from every player using the plugin.

> **Status:** in testing on the RuneScape plugin **beta** (developer) environment. It is not on mod.io yet.

## What it does

### This world
A summary at the top of the window, always visible:

- **Stage and location.** `INCOMING`, `PROTECTED`, `ATTACKABLE`, `SPAWNED` or `BOSS KILLED`, where it is,
  and how many tiles away you are.
- **Boss name and faction.** For example `Castellan Thantio the Terrifying (Zarosian)`.
- **Timing.** Time until the next marker after a kill, time until the demons spawn, how long the boss has been
  up, when it becomes attackable if left alone (about 6 minutes after spawning), and when it despawns
  (45 minutes after spawning).
- **Minions,** while you stand at a protected boss. Imp heralds, lesser and black demons, and which to kill next.

If you hop onto a world where the boss is already up, the plugin can't see where it is yet. **Open the world
map** and the location is picked up automatically.

### Finder tab
A table of every world with a flash mob that a plugin user has reported: **World, Location, Prefix, Suffix,
Phase and Time** (time to spawn, or time until the boss despawns).

- You can sort by location, prefix or suffix.
- You can hide prefixes and suffixes you don't care about, in the plugin's settings (the cog in the Plugin Hub's
  Manage tab), or under the plugin's button in the Plugins window.
- Each world stays listed until its boss despawns or its next hourly cycle starts, even after everyone has hopped
  away.
- The list refreshes about once a minute, and straight away when you report something or switch to the tab. It
  only refreshes while you're logged in, the window is open on the Finder tab, and you've moved the mouse or your
  character in the last 15 minutes. Idle clients stop asking the server, and start again as soon as you're back.

### My kills tab
- Kills tracked, with kill counts for each prefix and suffix.
- **Total drops** as item boxes, most valuable first. Values are Grand Exchange prices from the
  [GE Price Library](https://github.com/CerenMD/ge-prices-library); hover a box for its value.
- A table of your kills: **When, Value, Boss, Location, World**.

A kill counts when the boss dies near you **and drops loot for you**. Kill history is saved between sessions.
It is stored per device, so all your characters share it.

### Title scrolls tab
Each boss can drop a title scroll for its prefix or its suffix. Every tracked kill is sent to the server, which
pools kills and scroll drops from everyone. The table shows, for each title, your kills, your scrolls, and the
**pooled drop rate**, for example `1/45 (12 / 540)`.

## How it works
The plugin reads the game's own data. It needs no chat access.

| Information | Source |
|---|---|
| Time to the next spawn | Variable `DNDTRACKER_DEMON_FLASHMOB_TIME`: counts 15→0 before the spawn, sits at 0 while the boss is up, and jumps above 15 when the boss is killed |
| Boss location | Variable `DND_SUMMON_BOSS_CLIENT_LOCATION`, matched against the known spawn points |
| Stage, boss name, minions | The NPCs loaded around you |
| Your world | The friends list title (`Friends List / RuneScape 204`) |
| Loot | Ground items owned by you, within 5 tiles of where the boss died, within 5 seconds |

Spawn locations: six in the Wilderness (the only ones in the live game), plus eight test spawns that exist only
in the beta.

## Installing (beta / developer environment)

1. **Download the plugin.** Put this repository's `main.lua` and `plugin.json` in a folder named
   `demon-flash-mob-finder` inside your dev plugins folder, for example
   `C:\ProgramData\Jagex\RuneScape-BETA\dev_plugins\demon-flash-mob-finder`.
2. **Install the two dependencies** as sibling folders. Mod.io dependencies are not downloaded automatically in the
   developer environment, and the folder names must match exactly:
   - `dev_plugins\prettyui`: [PrettyUI](https://github.com/PrettyRS/prettyui) (its `main.lua`, `plugin.json`,
     `src\` and `resources\`)
   - `dev_plugins\gepl`: [GE Price Library](https://github.com/CerenMD/ge-prices-library) (its `main.lua`,
     `plugin.json`, `price_service.lua`, `settings.lua`, `ui.lua` and `util\`)
3. **Open the client console** with **Alt + `** and run:
   ```
   plugins_refresh
   pon demon-flash-mob-finder
   ppr demon-flash-mob-finder
   ```
   `ppr` asks for permissions. Allow **HTTP Access**: without it, the plugin can't share sightings, see other
   worlds or report kills. If the prompt doesn't work, the permission can also be toggled in the Plugin Hub's
   Manage tab after running `ppr`.
4. **Reload after changes** with `prl demon-flash-mob-finder`.

### Known beta quirks
- **The plugin turns off when you hop worlds.** Run `prl demon-flash-mob-finder` after each hop. Live plugins
  stay on through hops, so this looks like a beta limitation.
- **Your world comes from the friends list,** so keep it loaded. The status line under the Finder buttons
  shows which world your sightings are shared as.
- **The console is very chatty.** Debug variable logging is on (`DEBUG_LOG_VARS` near the top of `main.lua`).

## Testing feedback that helps most
- **Console lines** around anything that looks wrong. Pastes read newest-first, so the order matters.
- **`Boss location var: 0_xx_xx_xx_xx -> …` lines**, which refine the spawn coordinates, especially any that
  say `UNKNOWN - add this spawn`.
- **The `Loot for …` line when a title scroll drops**, which confirms the scroll's exact item name.

## Data sent to the server
Only flash mob data. No character names or account details are sent.

- **Sightings:** world number, spawn location, the boss's position, stage, boss name, faction and spawn timing.
- **Kills:** the boss's prefix and suffix, and which of those title scrolls dropped.

The server sees your IP address, as any web server does. It uses the address to rate-limit requests, and stores
kills under a **salted hash** of it, never the address itself, so one reporter's data can be capped or removed.

Test kills from the beta, including any made with developer cheats, are pooled in the same drop rate totals until
they are purged.

## Server
`src/index.js` is a Cloudflare Worker with one SQLite-backed Durable Object. Testers don't need it: the plugin
points at a running instance, set in `plugin.json` under `urls.finder`.

| Endpoint | Purpose |
|---|---|
| `POST /report` | `world\|location\|coord\|phase\|boss\|faction\|spawnIn`: a sighting for one world |
| `GET /active` | One line per listed world |
| `POST /kill` | `prefix\|suffix\|scrollTitles`: one tracked kill |
| `GET /droprates` | `title\|kills\|drops` per prefix and suffix |
| `GET /admin/reporters?days=N` | Admin: top reporters by kills over the last N days |
| `POST /admin/purge` | Admin: `reporter=<id>`, `before=<day number>`, `all` (kill data), or `sightings` |

### Protection against bad data
- **Validated fields.** Only real spawn locations, boss titles and factions are accepted. A boss name must be in
  the exact `Prefix Name the Suffix` form, and a scroll must match the boss's own prefix or suffix.
- **Rate limits per IP address.** About 20 sightings and 20 list reads a minute, and 30 kills an hour, well above
  what one real player needs.
- **Per-reporter daily caps.** One reporter can add at most 150 kills a day, and 3 scrolls of each title a day, to
  the pooled drop rates. Kills over the cap are accepted but not counted.
- **Admin cleanup.** Kills are stored per anonymised reporter per day, so a bad actor's data, or all beta test
  data, can be listed and purged. The pooled totals are rebuilt afterwards. Admin requests need the
  `ADMIN_TOKEN` secret.

### Running at scale
`/active` and `/droprates` are cached at the edge for 15 seconds and 5 minutes. With thousands of players
polling, most requests are then served from the cache instead of the Durable Object. **The Cache API only
works on a custom domain, not on `workers.dev`.** For large numbers of players:
1. Add a custom domain to the Worker in the Cloudflare dashboard, and point `urls.finder` at it.
2. Optionally add a Cloudflare **Cache Rule** for `/active` and `/droprates` that respects the `Cache-Control`
   header. Cached responses are then served without running the Worker at all.

### Deploying your own instance
Needs Node.js 22.12+ and a Cloudflare account.
```
npx wrangler deploy
npx wrangler secret put ADMIN_TOKEN      # any long random string; enables the admin endpoints
npx wrangler secret put REPORTER_SALT    # optional: any long random string used to hash reporter IPs
```
Then change `urls.finder` in `plugin.json` to your Worker's URL.

Admin example, using the day number of the cutoff date (days since 1970-01-01, so `20787` is 30 Nov 2026):
```
curl -H "Authorization: Bearer <token>" "https://<your-worker>/admin/reporters?days=7"
curl -H "Authorization: Bearer <token>" -X POST --data "before=20787" "https://<your-worker>/admin/purge"
```

## Files
| File | Purpose |
|---|---|
| `main.lua` | The plugin |
| `plugin.json` | Plugin manifest: name, permissions, dependencies, server URL |
| `src/index.js` | The server (Cloudflare Worker) |
| `wrangler.toml` | Worker deployment config |

## Credits
- UI built with [PrettyUI](https://github.com/PrettyRS/prettyui).
- Prices from the [GE Price Library](https://github.com/CerenMD/ge-prices-library) and the
  [RuneScape Wiki](https://runescape.wiki/) prices API.
- Flash mob mechanics from the RuneScape Wiki's *Demon Flash Mobs* page.
