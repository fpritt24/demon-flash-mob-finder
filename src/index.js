// Demon Flash Mob Finder: a Worker that forwards requests to one SQLite-backed Durable Object.
//
// POST /report     body: "world|location|coord|phase|boss|faction|spawnIn"
// GET  /active     returns one line per world: "world|location|coord|phase|boss|faction|spawnIn|ageSeconds"
// POST /kill       body: "prefix|suffix|scrollTitles" (scrollTitles comma separated, may be empty)
// GET  /droprates  returns one line per title: "title|kills|drops"
//
// Admin (requires the ADMIN_TOKEN secret, sent as "Authorization: Bearer <token>"):
// GET  /admin/reporters?days=N  top reporters by kills over the last N days: "reporter|kills|drops"
// POST /admin/purge             body: "reporter=<id>", "before=<day number>", "all" (kill data), or "sightings"
//
// spawnIn is seconds until the demons spawn (negative once they have spawned), or empty when unknown.
//
// Each world runs its own hourly cycle: a broadcast and marker appear, the demons spawn 15 minutes later, and the
// boss despawns 45 minutes after spawning, about a minute before the next broadcast on that world. Killing the boss
// moves the world to the "killed" phase, whose spawnIn is the time until the next cycle's spawn.
//
// Protection against bad data: every field is checked against the real spawn locations, boss titles, and factions;
// each IP address is rate limited per action; and kills are stored per anonymised reporter per day, with a daily cap
// on how much one reporter can add to the pooled drop rates, so a bad actor's data can be found and purged.

import { DurableObject } from "cloudflare:workers";

// Seconds a boss stays after spawning before it despawns, if it is not killed first
const BOSS_LIFETIME_SECONDS = 45 * 60;

// Seconds from one spawn to the next on the same world; a kill's next spawn is its spawn time plus this
const CYCLE_SECONDS = 60 * 60;

// Seconds a sighting stays listed past its expected despawn, allowing for the countdown's minute rounding
const DESPAWN_GRACE_SECONDS = 60;

// Seconds a sighting with an unknown spawn time stays listed without a fresh report
const TTL_SECONDS = 900;

// Largest gap between two reports' spawn times for them to count as the same event; a new hourly cycle on the
// same world is about 60 minutes later, so anything beyond this is a new event replacing the old one
const SAME_EVENT_SPAWN_GAP_SECONDS = 10 * 60;

// Phase ordering so stale reports never move a flash mob backwards within the same event
// ("spawned" means the demons are up but whether the boss is still protected is unknown)
const PHASE_RANK = { marker: 1, spawned: 2, protected: 3, attackable: 4, killed: 5 };

// Spawn location ids the plugin can report, plus "unknown" for a flash mob whose location is not known yet
const KNOWN_LOCATIONS = new Set([
  "green_dragons_south", "fort_forinthry_north", "daemonheim_west", "boneyard_north", "forgotten_cemetery",
  "wilderness_ruins", "west_ardougne_north", "poison_waste_north", "feldip_hills_ne", "edgeville_sw",
  "menaphos_north", "uzer_west", "port_phasmatys_sw", "garden_of_kharid_south", "unknown",
]);

// Boss prefixes and suffixes, the only titles accepted
const PREFIXES = ["Castellan", "Deacon", "Executioner", "General"];
const SUFFIXES = ["Blazing", "Corrupting", "Frostborn", "Glorious", "Infernal",
  "Obscured", "Pestilent", "Rending", "Shattering", "Terrifying"];
const KNOWN_TITLES = new Set([...PREFIXES, ...SUFFIXES]);

// A boss name is always "Prefix Name the Suffix", where Name may contain an apostrophe (Lim'uul)
const BOSS_NAME_PATTERN = new RegExp(`^(${PREFIXES.join("|")}) [A-Za-z']{2,20} the (${SUFFIXES.join("|")})$`);

// Factions a report may carry; empty means not known yet
const FACTIONS = new Set(["", "Zamorakian", "Zarosian"]);

// Requests each IP address may make per action within the window, well above what one real player needs
const RATE_LIMITS = {
  report: { max: 20, windowSeconds: 60 },     // sightings: changes plus a 5 minute heartbeat
  active: { max: 20, windowSeconds: 60 },     // worlds list: one poll a minute
  kill: { max: 30, windowSeconds: 3600 },     // kills: a boss takes minutes to find and kill
  droprates: { max: 20, windowSeconds: 3600 },
};

// Most kills one reporter can add to the pooled drop rates per day; more are accepted but not counted
const MAX_KILLS_PER_REPORTER_DAY = 150;

// Most scrolls of one title one reporter can add per day; a kill beyond this still counts, its scroll does not
const MAX_SCROLLS_PER_REPORTER_DAY = 3;

// Seconds the edge caches the read-only lists, so most polls never reach the Durable Object
const CACHE_SECONDS = { "/active": 15, "/droprates": 300 };

// Builds a plain-text response with the given status code and optional extra headers
function text(status, body, headers = {}) {
  return new Response(body, {
    status,
    headers: { "Content-Type": "text/plain; charset=utf-8", ...headers },
  });
}

// Returns the current day number (days since 1970-01-01 UTC), the unit kill data is grouped by
function dayNumber(seconds) {
  return Math.floor(seconds / 86400);
}

export class Finder extends DurableObject {
  // Opens the object's SQLite storage and creates the sightings and kill tables
  constructor(ctx, env) {
    super(ctx, env);
    this.env = env;
    this.sql = ctx.storage.sql;
    this.sql.exec("DROP TABLE IF EXISTS mobs");
    this.sql.exec(`CREATE TABLE IF NOT EXISTS sightings (
      world     INTEGER PRIMARY KEY,
      location  TEXT    NOT NULL,
      coord     INTEGER NOT NULL,
      phase     TEXT    NOT NULL,
      boss      TEXT    NOT NULL,
      faction   TEXT    NOT NULL,
      spawn_at  INTEGER,
      updated   INTEGER NOT NULL
    )`);
    // Pooled kill and title scroll totals per prefix or suffix, kept in step with reporter_days
    this.sql.exec(`CREATE TABLE IF NOT EXISTS titles (
      title  TEXT    PRIMARY KEY,
      kills  INTEGER NOT NULL DEFAULT 0,
      drops  INTEGER NOT NULL DEFAULT 0
    )`);
    // The same counts per anonymised reporter per day, so one reporter's data can be capped, found, and purged
    this.sql.exec(`CREATE TABLE IF NOT EXISTS reporter_days (
      reporter  TEXT    NOT NULL,
      day       INTEGER NOT NULL,
      title     TEXT    NOT NULL,
      kills     INTEGER NOT NULL DEFAULT 0,
      drops     INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (reporter, day, title)
    )`);

    // Request counts per "action|ip": { windowStart, count }; kept in memory, so it resets if the object restarts
    this.rateCounts = new Map();
  }

  // Returns true if this IP is over its limit for the action, counting this request
  isRateLimited(action, ip) {
    const limit = RATE_LIMITS[action];
    const now = Math.floor(Date.now() / 1000);
    const key = action + "|" + ip;
    let entry = this.rateCounts.get(key);
    if (entry === undefined || now - entry.windowStart >= limit.windowSeconds) {
      entry = { windowStart: now, count: 0 };
      this.rateCounts.set(key, entry);
    }
    entry.count += 1;

    // Drops expired entries now and then so the map cannot grow without bound
    if (this.rateCounts.size > 50000) {
      for (const [k, e] of this.rateCounts) {
        if (now - e.windowStart >= 3600) this.rateCounts.delete(k);
      }
    }
    return entry.count > limit.max;
  }

  // Returns an anonymised, stable id for the reporter: a salted hash of their IP address, never the address itself
  async reporterId(ip) {
    const salt = this.env.REPORTER_SALT || "demon-flash-mob-finder";
    const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(salt + "|" + ip));
    return [...new Uint8Array(digest).slice(0, 8)].map((b) => b.toString(16).padStart(2, "0")).join("");
  }

  // Routes requests to the sighting, kill, drop rate, and admin handlers, applying the per-IP rate limits
  async fetch(request) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "");
    const ip = request.headers.get("CF-Connecting-IP") || "unknown";

    if (path.startsWith("/admin/")) {
      return this.handleAdmin(request, path, url);
    }

    const routes = {
      "POST /report": ["report", () => request.text().then((b) => this.handleReport(b))],
      "GET /active": ["active", () => this.handleActive()],
      "POST /kill": ["kill", () => request.text().then((b) => this.handleKill(b, ip))],
      "GET /droprates": ["droprates", () => this.handleDropRates()],
    };
    const route = routes[request.method + " " + path];
    if (route === undefined) return text(404, "not found");

    const [action, handler] = route;
    if (this.isRateLimited(action, ip)) return text(429, "rate limited");
    return handler();
  }

  // Validates a report and inserts, merges, or deletes that world's sighting
  handleReport(body) {
    const parts = body.trim().split("|");
    if (parts.length !== 7) return text(400, "expected 7 fields");

    // A boss name or faction in an unexpected form is dropped rather than rejecting the whole sighting
    const [worldText, location, coordText, phase, bossText, factionText, spawnInText] = parts;
    const boss = BOSS_NAME_PATTERN.test(bossText) ? bossText : "";
    const faction = FACTIONS.has(factionText) ? factionText : "";
    const world = Number(worldText);
    const coord = Number(coordText);
    const spawnIn = spawnInText === "" ? null : Number(spawnInText);

    if (!Number.isInteger(world) || world < 1 || world > 511) return text(400, "bad world");
    if (!KNOWN_LOCATIONS.has(location)) return text(400, "bad location");
    if (!Number.isInteger(coord) || coord < -1 || coord > 2147483647) return text(400, "bad coord");
    if (phase !== "ended" && !(phase in PHASE_RANK)) return text(400, "bad phase");
    if (spawnIn !== null && (!Number.isInteger(spawnIn) || spawnIn < -3600 || spawnIn > 3600)) {
      return text(400, "bad spawnIn");
    }

    const now = Math.floor(Date.now() / 1000);
    let spawnAt = spawnIn === null ? null : now + spawnIn;

    // An "ended" report clears the world immediately
    if (phase === "ended") {
      this.sql.exec("DELETE FROM sightings WHERE world = ?", world);
      return text(200, "OK");
    }

    const existing = this.sql.exec("SELECT * FROM sightings WHERE world = ?", world).toArray()[0];

    // A kill reported without a time (the reporter did not see the spawn) takes its next spawn from the spawn time
    // stored for the boss that was just killed: one cycle after that spawn
    if (phase === "killed" && spawnAt === null && existing !== undefined && existing.phase !== "killed"
        && existing.spawn_at !== null) {
      spawnAt = existing.spawn_at + CYCLE_SECONDS;
    }

    // Same event means same location and, when both spawn times are known, spawn times close together; without
    // spawn times it falls back to the old sighting being recent. Anything else is a new cycle replacing the row.
    // A kill only merges with other kill reports, so the next cycle's marker replaces it rather than merging into it
    let sameEvent = existing !== undefined
      && existing.location === location
      && (existing.phase === "killed") === (phase === "killed");
    if (sameEvent) {
      sameEvent = spawnAt !== null && existing.spawn_at !== null
        ? Math.abs(spawnAt - existing.spawn_at) <= SAME_EVENT_SPAWN_GAP_SECONDS
        : now - existing.updated <= TTL_SECONDS;
    }

    // Within the same event, keeps the higher phase and fills in any fields this report lacks
    const mergedPhase = sameEvent && PHASE_RANK[existing.phase] > PHASE_RANK[phase] ? existing.phase : phase;
    const mergedBoss = boss || (sameEvent ? existing.boss : "");
    const mergedFaction = faction || (sameEvent ? existing.faction : "");
    const mergedCoord = coord >= 0 ? coord : (sameEvent ? existing.coord : -1);
    const mergedSpawnAt = spawnAt !== null ? spawnAt : (sameEvent ? existing.spawn_at : null);

    this.sql.exec(
      `INSERT OR REPLACE INTO sightings
         (world, location, coord, phase, boss, faction, spawn_at, updated)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      world, location, mergedCoord, mergedPhase, mergedBoss, mergedFaction, mergedSpawnAt, now
    );
    return text(200, "OK");
  }

  // Records one player's kill: one kill each for the boss's prefix and suffix, and one drop for each title whose
  // scroll the player received, both per reporter per day and in the pooled totals. A reporter over their daily
  // caps gets "IGNORED" (still a 200, so the plugin marks the kill sent and stops retrying it).
  async handleKill(body, ip) {
    const parts = body.trim().split("|");
    if (parts.length !== 3) return text(400, "expected 3 fields");

    const [prefix, suffix, scrollText] = parts;
    if (!PREFIXES.includes(prefix) || !SUFFIXES.includes(suffix)) return text(400, "bad title");
    const scrolls = scrollText === "" ? [] : scrollText.split(",");
    if (scrolls.length > 2 || scrolls.some((s) => s !== prefix && s !== suffix)) {
      return text(400, "scroll does not match boss");
    }

    const reporter = await this.reporterId(ip);
    const day = dayNumber(Math.floor(Date.now() / 1000));

    // Each kill adds one to two title rows, so the reporter's kills today are half their summed title kills
    const today = this.sql.exec(
      "SELECT COALESCE(SUM(kills), 0) AS k FROM reporter_days WHERE reporter = ? AND day = ?", reporter, day
    ).one();
    if (today.k / 2 >= MAX_KILLS_PER_REPORTER_DAY) return text(200, "IGNORED");

    const bumpReporter = `INSERT INTO reporter_days (reporter, day, title, kills, drops) VALUES (?, ?, ?, 1, ?)
      ON CONFLICT(reporter, day, title) DO UPDATE SET kills = kills + 1, drops = drops + excluded.drops`;
    const bumpTotal = `INSERT INTO titles (title, kills, drops) VALUES (?, 1, ?)
      ON CONFLICT(title) DO UPDATE SET kills = kills + 1, drops = drops + excluded.drops`;
    for (const title of [prefix, suffix]) {
      let drop = scrolls.includes(title) ? 1 : 0;
      if (drop > 0) {
        const row = this.sql.exec(
          "SELECT drops FROM reporter_days WHERE reporter = ? AND day = ? AND title = ?", reporter, day, title
        ).toArray()[0];
        if (row !== undefined && row.drops >= MAX_SCROLLS_PER_REPORTER_DAY) drop = 0;
      }
      this.sql.exec(bumpReporter, reporter, day, title, drop);
      this.sql.exec(bumpTotal, title, drop);
    }
    return text(200, "OK");
  }

  // Returns one line per title: "title|kills|drops"
  handleDropRates() {
    const rows = this.sql.exec("SELECT * FROM titles ORDER BY title").toArray();
    return text(200, rows.map((r) => [r.title, r.kills, r.drops].join("|")).join("\n"));
  }

  // Removes expired sightings and returns the rest. A sighting with a known spawn time stays until its boss would
  // despawn, which is when that world's next cycle starts, however long since the last report; one without a spawn
  // time falls back to the time since its last report.
  handleActive() {
    const now = Math.floor(Date.now() / 1000);
    this.sql.exec(
      `DELETE FROM sightings
        WHERE (spawn_at IS NOT NULL AND spawn_at + ? < ?)
           OR (spawn_at IS NULL AND updated < ?)`,
      BOSS_LIFETIME_SECONDS + DESPAWN_GRACE_SECONDS, now, now - TTL_SECONDS
    );

    const rows = this.sql.exec("SELECT * FROM sightings ORDER BY world").toArray();
    const lines = rows.map((r) => {
      const spawnIn = r.spawn_at === null ? "" : r.spawn_at - now;
      return [r.world, r.location, r.coord, r.phase, r.boss, r.faction, spawnIn, now - r.updated].join("|");
    });
    return text(200, lines.join("\n"));
  }

  // Admin endpoints for finding and removing bad data; disabled unless the ADMIN_TOKEN secret is set
  async handleAdmin(request, path, url) {
    const token = this.env.ADMIN_TOKEN;
    if (!token || request.headers.get("Authorization") !== "Bearer " + token) return text(403, "forbidden");

    // Top reporters by kills over the last N days, to spot anyone adding far more than a real player could
    if (request.method === "GET" && path === "/admin/reporters") {
      const days = Math.max(1, Math.min(365, Number(url.searchParams.get("days")) || 7));
      const since = dayNumber(Math.floor(Date.now() / 1000)) - days + 1;
      const rows = this.sql.exec(
        `SELECT reporter, SUM(kills) / 2 AS kills, SUM(drops) AS drops FROM reporter_days
          WHERE day >= ? GROUP BY reporter ORDER BY kills DESC LIMIT 50`, since
      ).toArray();
      return text(200, rows.map((r) => [r.reporter, r.kills, r.drops].join("|")).join("\n"));
    }

    // Deletes kill data for one reporter, before a day, or all of it, then rebuilds the pooled totals from what is
    // left; "sightings" clears the worlds list instead
    if (request.method === "POST" && path === "/admin/purge") {
      const body = (await request.text()).trim();
      let removed;
      if (body === "sightings") {
        removed = this.sql.exec("DELETE FROM sightings").rowsWritten;
        return text(200, "removed " + removed + " sightings");
      } else if (body === "all") {
        removed = this.sql.exec("DELETE FROM reporter_days").rowsWritten;
      } else if (body.startsWith("reporter=")) {
        removed = this.sql.exec("DELETE FROM reporter_days WHERE reporter = ?", body.slice(9)).rowsWritten;
      } else if (body.startsWith("before=") && Number.isInteger(Number(body.slice(7)))) {
        removed = this.sql.exec("DELETE FROM reporter_days WHERE day < ?", Number(body.slice(7))).rowsWritten;
      } else {
        return text(400, "expected reporter=<id>, before=<day number>, all, or sightings");
      }
      this.sql.exec("DELETE FROM titles");
      this.sql.exec(
        "INSERT INTO titles (title, kills, drops) SELECT title, SUM(kills), SUM(drops) FROM reporter_days GROUP BY title"
      );
      return text(200, "removed " + removed + " reporter-day rows; totals rebuilt");
    }
    return text(404, "not found");
  }
}

export default {
  // Forwards the API paths to the single global Durable Object. The read-only lists are cached at the edge for a
  // few seconds, so thousands of polling plugins mostly get the cached copy instead of reaching the object. (The
  // Cache API only takes effect on a custom domain, not on workers.dev.)
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "");
    const isApi = ["/report", "/active", "/kill", "/droprates"].includes(path) || path.startsWith("/admin/");
    if (!isApi) return text(404, "not found");

    const stub = env.FINDER.get(env.FINDER.idFromName("global"));
    const cacheSeconds = request.method === "GET" ? CACHE_SECONDS[path] : undefined;
    if (cacheSeconds === undefined) return stub.fetch(request);

    const cacheKey = new Request(url.origin + path, { method: "GET" });
    const cached = await caches.default.match(cacheKey);
    if (cached) return cached;

    const fresh = await stub.fetch(request);
    if (fresh.status !== 200) return fresh;
    const response = text(200, await fresh.text(), { "Cache-Control": "public, max-age=" + cacheSeconds });
    ctx.waitUntil(caches.default.put(cacheKey, response.clone()));
    return response;
  },
};
