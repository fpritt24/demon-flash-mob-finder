print("Demon Flash Mob Finder initialized!")

---------------------------------------------------------------------------
-- Settings
---------------------------------------------------------------------------

-- Approximate seconds per server cycle, used to convert cycle counts to time
local SECONDS_PER_SERVER_CYCLE = 0.6

-- Maximum tile distance from a spawn point for the boss to count as being at that location
local SPAWN_MATCH_RANGE = 50

-- World-wide variable holding the boss's location, or -1 when no flash mob is active
local VAR_BOSS_LOCATION = "DND_SUMMON_BOSS_CLIENT_LOCATION"

-- World-wide variable counting down in minutes from 15 to 0 until the demons spawn; it jumps back to 15 when the
-- world's next hourly cycle starts
local VAR_FLASHMOB_TIME = "DNDTRACKER_DEMON_FLASHMOB_TIME"

-- Variable domains searched, in order, when reading a variable's current value at startup
local VAR_DOMAINS = { "VarPlayer", "VarClient" }

-- When true, prints every variable change the client receives
local DEBUG_LOG_VARS = true

-- Highest world number accepted from the friends list (the server accepts the same range)
local MAX_WORLD_NUMBER = 511

-- Seconds between fetches of the all-worlds list from the finder server
local POLL_INTERVAL_SECONDS = 60

-- Up to this many extra seconds are added to each poll at random, so thousands of plugins don't poll in step
local POLL_JITTER_SECONDS = 15

-- Seconds without mouse movement or the player moving after which polling stops, so idle clients left running
-- don't keep polling; it resumes on the next activity
local IDLE_STOP_SECONDS = 15 * 60

-- Seconds between repeat reports of an unchanged sighting, refreshing its details on the server
local REPORT_HEARTBEAT_SECONDS = 300

-- Seconds a boss stays after spawning before it despawns if not killed; the next cycle's countdown starts shortly
-- after, so each world runs a 15 minute countdown, then up to 45 minutes of boss, every hour
local BOSS_LIFETIME_SECONDS = 45 * 60

-- Seconds from one spawn to the next on the same world; after a kill, the next spawn is the last spawn plus this
local CYCLE_SECONDS = 60 * 60

-- Seconds between the marker appearing and the demons spawning. The countdown always counts to the next spawn, so a
-- value above this means the boss was killed and the next cycle's marker has not appeared yet.
local MARKER_LEAD_SECONDS = 15 * 60

-- Seconds after spawning for the boss to siphon all of its lesser and black demons and become attackable when no
-- one interferes; a boss that has been up this long is shown as attackable even if it was last seen protected
local BOSS_SIPHON_SECONDS = 6 * 60

-- Size of the finder window the first time it opens; after that its last position and size are remembered
local WINDOW_DEFAULT_WIDTH = 560
local WINDOW_DEFAULT_HEIGHT = 600

-- Smallest size the finder window can be resized to
local WINDOW_MIN_WIDTH = 420
local WINDOW_MIN_HEIGHT = 520

-- Gap between the window edge and its contents, matching PrettyUI's flow layout padding
local WINDOW_PADDING = 14

-- Smallest height of the worlds table, kept when the window is too short to fit it
local TABLE_MIN_HEIGHT = 120

-- Tiles from the boss's last position within which the player must be when it disappears for a kill to be tracked
local KILL_TRACK_RANGE = 25

-- Tiles from the boss's death position within which loot owned by the player counts as that boss's drop; the drop
-- lands on the boss's tile, so this stays tight to avoid picking up minion drops nearby
local LOOT_RANGE = 5

-- Seconds after the boss disappears during which owned loot is collected for it; the drop lands at once, so this
-- stays short to avoid picking up loot from whatever the player kills next
local KILL_WINDOW_SECONDS = 5

-- Seconds owned loot is remembered before the boss disappears, in case the drop arrives first
local LOOT_BUFFER_SECONDS = 10

-- Most kills kept in the saved kill log; the oldest are dropped first
local MAX_KILL_LOG = 200

-- Size of the loot grid on the My kills tab; past columns x rows different items, the smallest totals are left out
local LOOT_GRID_COLUMNS = 10
local LOOT_GRID_ROWS = 3

-- Seconds between fetches of the pooled title scroll drop rates from the finder server
local DROP_RATE_POLL_SECONDS = 900

-- Seconds to wait before resending a kill report that failed
local KILL_REPORT_RETRY_SECONDS = 30

-- Boss title words: the first word of the boss name is the prefix, the word after "the" is the suffix
local BOSS_PREFIXES = { "Castellan", "Deacon", "Executioner", "General" }
local BOSS_SUFFIXES = { "Blazing", "Corrupting", "Frostborn", "Glorious", "Infernal",
                        "Obscured", "Pestilent", "Rending", "Shattering", "Terrifying" }

-- Sort modes for the all-worlds list, in button order: key stored in settings and the button label
local SORT_MODES = {
    { key = "location", label = "Location" },
    { key = "prefix",   label = "Prefix" },
    { key = "suffix",   label = "Suffix" },
}

---------------------------------------------------------------------------
-- Known spawn locations
-- name:    label shown in the UI
-- coord:   spawn coordinate, "level_mapSquareX_mapSquareZ_localX_localZ", or nil until measured in game; a spawn
--          without one shows as an unknown location, since the boss location variable is matched against these
---------------------------------------------------------------------------

local SPAWN_LOCATIONS = {
    -- Wilderness: the only spawns in the live game
    { id = "green_dragons_south",    name = "South of Wilderness green dragons", coord = "0_46_56_39_10" },
    { id = "fort_forinthry_north",   name = "North of Fort Forinthry",       coord = "0_51_56_26_57" },
    { id = "daemonheim_west",        name = "West of Daemonheim",            coord = "0_52_57_20_15" },
    { id = "boneyard_north",         name = "North of Boneyard",             coord = "0_50_57_59_53" },
    { id = "forgotten_cemetery",     name = "Forgotten Cemetery",            coord = "0_46_58_36_14" },
    { id = "wilderness_ruins",       name = "Wilderness Ruins",              coord = "0_50_58_23_17" },

    -- Outside the Wilderness: beta test spawns only, harmless in the live game where they never occur
    { id = "west_ardougne_north",    name = "North of West Ardougne",        coord = "0_39_52_44_23" },
    { id = "poison_waste_north",     name = "North of Poison Waste",         coord = "0_35_48_16_62" },
    { id = "feldip_hills_ne",        name = "NE Feldip Hills",               coord = "0_40_46_28_33" },
    { id = "edgeville_sw",           name = "SW of Edgeville",               coord = "0_47_54_59_11" },
    { id = "menaphos_north",         name = "North of Menaphos",             coord = "0_50_44_2_33" },
    { id = "uzer_west",              name = "West of Uzer",                  coord = "0_53_48_59_21" },
    { id = "port_phasmatys_sw",      name = "SW of Port Phasmatys",          coord = "0_56_53_40_39" },
    { id = "garden_of_kharid_south", name = "South of Garden of Kharid",     coord = "0_51_51_44_3" },
}

---------------------------------------------------------------------------
-- Coordinate and spawn helpers
---------------------------------------------------------------------------

-- Parses a "level_msX_msZ_localX_localZ" string into a CoordGrid, or returns nil if malformed
local function parseCoord(text)
    local parts = {}
    for num in string.gmatch(text, "%d+") do
        table.insert(parts, tonumber(num))
    end
    if #parts ~= 5 then
        print("WARNING: bad spawn coordinate '" .. text .. "'")
        return nil
    end
    return CoordGrid.new(parts[1], parts[2], parts[3], parts[4], parts[5])
end

-- Returns the tile distance between two coords as the larger of the X and Z gaps, or nil across levels
local function tileDistance(a, b)
    if a.level ~= b.level then
        return nil
    end
    return math.max(math.abs(a.x - b.x), math.abs(a.z - b.z))
end

-- Formats a CoordGrid in the same underscore format used by the spawn list
local function formatCoord(c)
    return c.level .. "_" .. c.mapSquareX .. "_" .. c.mapSquareZ .. "_" .. c.localX .. "_" .. c.localZ
end

-- Boss title words as lookup sets, used to validate words parsed from a boss name
local PREFIX_SET, SUFFIX_SET = {}, {}
for _, word in ipairs(BOSS_PREFIXES) do PREFIX_SET[word] = true end
for _, word in ipairs(BOSS_SUFFIXES) do SUFFIX_SET[word] = true end

-- Splits a boss name like "Castellan Thantio the Terrifying" into its prefix and suffix, each nil if not recognised
local function bossTitle(name)
    if name == nil or name == "" then
        return nil, nil
    end
    local prefix = string.match(name, "^(%a+)")
    local suffix = string.match(name, "%s[Tt]he%s+(%a+)%s*$")
    return PREFIX_SET[prefix] and prefix or nil, SUFFIX_SET[suffix] and suffix or nil
end

-- Returns the boss's faction from its main name (the word after the prefix), or "" if there is no name. Every
-- Zamorakian main name contains an apostrophe (Lim'uul, T'lon) and no Zarosian one does (Thantio, Acidius).
local function bossFaction(name)
    local mainName = name and string.match(name, "^%a+%s+(%S+)")
    if mainName == nil then
        return ""
    end
    return string.find(mainName, "'", 1, true) and "Zamorakian" or "Zarosian"
end

-- Spawns keyed by id, used to name locations in the all-worlds list
local SPAWNS_BY_ID = {}

-- Converts each spawn's coordinate string into a CoordGrid once at load and indexes it by id
for _, spawn in ipairs(SPAWN_LOCATIONS) do
    spawn.grid = spawn.coord and parseCoord(spawn.coord)
    SPAWNS_BY_ID[spawn.id] = spawn
end

-- Returns the closest known spawn within range of a coordinate and its distance, or nil if none
local function identifyLocation(coord)
    local bestSpawn, bestDist = nil, nil
    for _, spawn in ipairs(SPAWN_LOCATIONS) do
        if spawn.grid ~= nil then
            local dist = tileDistance(coord, spawn.grid)
            if dist ~= nil and dist <= SPAWN_MATCH_RANGE and (bestDist == nil or dist < bestDist) then
                bestSpawn, bestDist = spawn, dist
            end
        end
    end
    return bestSpawn, bestDist
end

-- Converts a location variable value into a CoordGrid, or nil for -1, missing, or placeholder values
local function toCoordGrid(value)
    if value == nil then
        return nil
    end

    local coord
    if type(value) == "number" then
        if value < 0 then
            return nil
        end
        coord = CoordGrid.new(value)
    else
        -- Non-numeric values are already CoordGrid objects when the variable's value type is COORDGRID
        coord = value
    end

    -- Tile (0, 0) is the map corner and never a real spawn; it is the placeholder seen after a world hop
    if coord.x == 0 and coord.z == 0 then
        return nil
    end
    return coord
end

---------------------------------------------------------------------------
-- Config lookups
---------------------------------------------------------------------------

-- Looks up an NPCType by config name and warns in the console if it does not exist
local function getConfig(configName)
    local cfg = config.NPC[configName]
    if cfg == nil then
        print("WARNING: config.NPC." .. configName .. " not found")
    end
    return cfg
end

-- All NPC configs involved in a demon flash mob, keyed by role
local CFG = {
    marker   = getConfig("DND_SUMMON_FLASH_MOB_MARKER"),
    bossNC   = getConfig("DND_SUMMON_BOSS_NC"),
    boss     = getConfig("DND_SUMMON_BOSS"),
    imp      = getConfig("DND_SUMMON_IMP"),
    lesserNC = getConfig("DND_SUMMON_LESSER_DEMON_NC"),
    lesser   = getConfig("DND_SUMMON_LESSER_DEMON"),
    blackNC  = getConfig("DND_SUMMON_BLACK_DEMON_NC"),
    black    = getConfig("DND_SUMMON_BLACK_DEMON"),
}

-- Searches each variable domain for a variable by name and returns its VarType, or nil if not found
local function findVar(varName)
    for _, domain in ipairs(VAR_DOMAINS) do
        local ok, found = pcall(function()
            return var[domain][varName]
        end)
        if ok and found ~= nil then
            return found
        end
    end
    return nil
end

---------------------------------------------------------------------------
-- UI
---------------------------------------------------------------------------

-- The PrettyUI window and the components that the functions below update. They are created by buildWindow near the
-- end of the file, once every callback they need has been defined.
local finderWindow    -- movable, resizable window holding everything below
local worldTitle     -- heading naming the player's current world
local summaryText    -- this world's flash mob: stage, location, boss, timing, and minions when nearby
local statusText      -- all-worlds header: last update, filter count, errors and hints
local worldsTable     -- one row per world with a reported flash mob
local sortButtons = {} -- sort mode key -> toggle button choosing how the table is sorted
local tabs            -- Finder and My kills tabs below the world summary
local killsText       -- My kills tab header: total kills, kills per prefix and suffix, and how kills are counted
local lootGrid        -- My kills tab: every item dropped across all tracked kills, as item boxes
local dropsTable      -- My kills tab: each tracked kill, newest first
local scrollsTable    -- Title scrolls tab: per title, the player's kills and scrolls and the pooled drop rate

-- Sets a text component's content, reflowing the window only when the line count changes so following rows move
local function setText(component, content)
    if component == nil or component.content == content then
        return
    end
    local _, oldLines = string.gsub(component.content or "", "<br>", "")
    local _, newLines = string.gsub(content, "<br>", "")
    component.content = content
    if oldLines ~= newLines and finderWindow ~= nil then
        finderWindow:RefreshLayout()
    end
end

---------------------------------------------------------------------------
-- State
---------------------------------------------------------------------------

-- Running count of server cycles since the plugin loaded
local serverCycle = 0

-- Current local flash mob phase: "none", "marker", "protected", or "attackable"
local currentPhase = "none"

-- Server cycle at which the current local phase began
local phaseStartCycle = 0

-- Most recently seen boss flavor name, kept so it survives the NC-to-attackable swap
local lastBossName = nil

-- Spawn identified for the local flash mob, locked in from the first matching sighting
local currentSpawn = nil

-- Active flash mob from the world-wide location variable: { coord, spawn, cycle }
local varBoss = nil

-- Latest value of the countdown variable and the cycle it last changed: { value, cycle }
local flashmobTime = nil

-- Position of the locally loaded flash mob anchor entity, or nil when none is loaded
local localAnchorCoord = nil

-- Server cycle at which this world's countdown was seen reaching 0 (the demons spawning), or nil if not seen this cycle
local spawnSeenCycle = nil

-- True once the attackable boss has disappeared near the player this cycle, so the world counts as killed straight
-- away instead of waiting for the countdown to jump; the countdown or the next cycle's marker then takes over
local bossKilledLocally = false

-- Last report sent to the server, without the boss position or timing, and the cycle it was sent: { key, cycle }
local lastReport = nil

-- Latest all-worlds list from the server and the cycle it arrived: { rows, cycle }
local allWorlds = nil

-- Error text from the last failed all-worlds fetch, or nil if the last fetch succeeded
local allWorldsError = nil

-- Server cycle at which the all-worlds list was last requested
local lastPollCycle = nil

-- Seconds to wait after lastPollCycle before the next poll: the interval plus this poll's random jitter
local nextPollDelay = POLL_INTERVAL_SECONDS

-- Server cycle of the last mouse movement or player movement, and the values they were compared against
local lastActivityCycle = 0
local lastMouseKey = nil
local lastPlayerKey = nil

-- Game state from the most recent GameStateChanged event; 30 is in game, assumed at load
local currentGameState = 30

-- World number last read from the friends list, or nil if the list is not loaded; reporting is off while nil
local friendsListWorld = nil

-- True when the worlds table needs rebuilding because the list, sort, filters, or world number changed
local worldsTableDirty = true

-- Current all-worlds sort mode key from SORT_MODES, remembered between sessions
local sortMode = PersistentDB:GetString("sortMode") or "location"

-- Saved kill history, newest last: { kills = { { boss, prefix, suffix, location, world, time, loot } } }, where time
-- is the game clock in minutes since 1970 UTC (missing on kills saved before timestamps) and loot is
-- { [itemID as string] = { name, count } }; kills saved before item IDs were kept have { [name] = count } instead
local killLog = PersistentDB:GetStructuredData("killLog") or {}
killLog.kills = killLog.kills or {}

-- Renames locations in kills saved under an older spawn name
local RENAMED_LOCATIONS = {
    ["SW of Dark Warriors' Fortress"] = "South of Wilderness green dragons",
    ["NE of Wilderness altar"] = "North of Fort Forinthry",
}
for _, kill in ipairs(killLog.kills) do
    kill.location = RENAMED_LOCATIONS[kill.location] or kill.location
end

-- True when the My kills and Title scrolls tabs need rebuilding because a kill was recorded or rates arrived
local killsTabDirty = true

-- Pooled kills and title scroll drops per title from the finder server: { [title] = { kills, drops } }
local dropRates = nil

-- Server cycle at which drop rates were last requested
local lastDropRatePoll = nil

-- True while a kill report is in flight, so kills are sent one at a time
local killReportActive = false

-- Server cycle before which a failed kill report is not resent
local killReportRetryAt = 0

-- Kill being collected after the attackable boss disappeared near the player:
-- { boss, location, coord, cycle, loot = { [itemID as string] = { name, count } } }
local pendingKill = nil

-- Owned loot seen recently, kept briefly in case it arrives before the boss disappears: { { item, count, coord, cycle } }
local recentLoot = {}

-- Last position of the attackable boss, where its drop will land
local lastBossCoord = nil

-- Prefix and suffix words unticked in the settings window, remembered between sessions; storing hidden words
-- rather than shown ones means newly added words start visible
local hiddenTitles = PersistentDB:GetStructuredData("hiddenTitles") or {}
hiddenTitles.prefix = hiddenTitles.prefix or {}
hiddenTitles.suffix = hiddenTitles.suffix or {}

-- Clears all world-specific state, used when the player changes world or logs out
local function resetWorldState()
    currentPhase = "none"
    phaseStartCycle = serverCycle
    lastBossName = nil
    currentSpawn = nil
    varBoss = nil
    flashmobTime = nil
    localAnchorCoord = nil
    spawnSeenCycle = nil
    bossKilledLocally = false
    lastReport = nil

    -- The world number belongs to the old world, so it is re-read from the friends list to avoid reporting under the
    -- wrong world
    friendsListWorld = nil
end

---------------------------------------------------------------------------
-- Entity helpers
---------------------------------------------------------------------------

-- Returns every valid loaded entity using the config directly or as a MultiNPC parent, deduplicated by uid
local function getEntities(cfg)
    local result = {}
    if cfg == nil then
        return result
    end
    local seen = {}
    local function addAll(list)
        for _, npc in ipairs(list) do
            if npc.isValid and not seen[npc.uid] then
                seen[npc.uid] = true
                table.insert(result, npc)
            end
        end
    end
    addAll(NPCList.ByConfig(cfg))
    addAll(NPCList.ByParentConfig(cfg))
    return result
end

-- Returns the entity's flavor display name, or the config's generic name if the display name is empty
local function entityName(npc, cfg)
    local name = npc.displayName
    if name == nil or name == "" then
        return cfg.name
    end
    return name
end

-- Converts a server-cycle span into whole seconds
local function elapsedSeconds(sinceCycle)
    return math.floor((serverCycle - sinceCycle) * SECONDS_PER_SERVER_CYCLE)
end

-- Returns the local player's CoordGrid, or nil if no player entity is available
local function playerCoord()
    if not Player.IsAvailable() then
        return nil
    end
    local entity = Player.GetEntity()
    if entity == nil or not entity.isValid then
        return nil
    end
    return entity.coordGrid
end

---------------------------------------------------------------------------
-- World-wide status display
---------------------------------------------------------------------------

-- Returns seconds until this world's demons spawn (negative once they have), or nil if the spawn time is unknown.
-- After a kill seen near the player, it is the time to the next cycle's spawn: one cycle after the seen spawn.
local function spawnIn()
    if flashmobTime ~= nil and flashmobTime.value > 0 then
        -- The countdown changes once a minute, so the time since its last change is taken off its value
        return math.max(0, flashmobTime.value * 60 - elapsedSeconds(flashmobTime.cycle))
    end
    if spawnSeenCycle ~= nil then
        if bossKilledLocally then
            return CYCLE_SECONDS - elapsedSeconds(spawnSeenCycle)
        end
        return -elapsedSeconds(spawnSeenCycle)
    end
    return nil
end

---------------------------------------------------------------------------
-- Local status evaluation
---------------------------------------------------------------------------

-- Gathers the loaded entities for every flash mob role into a single snapshot table
local function takeSnapshot()
    local snap = {}
    for role, cfg in pairs(CFG) do
        snap[role] = getEntities(cfg)
    end
    return snap
end

-- Decides the local flash mob phase from a snapshot, prioritising the most advanced stage present
local function determinePhase(snap)
    if #snap.boss > 0 then
        return "attackable"
    elseif #snap.bossNC > 0 then
        return "protected"
    elseif #snap.marker > 0 then
        return "marker"
    end
    return "none"
end

-- Returns the entity whose position represents the flash mob in the current phase
local function anchorEntity(snap, phase)
    if phase == "attackable" then
        return snap.boss[1]
    elseif phase == "protected" then
        return snap.bossNC[1]
    elseif phase == "marker" then
        return snap.marker[1]
    end
    return nil
end

-- Returns the instruction for what to kill next while the boss is protected
local function nextStepText(snap)
    if #snap.imp > 0 then
        return "Kill the imps to unlock the lesser demons"
    elseif #snap.lesser > 0 then
        return "Kill the lesser demons to unlock the black demons"
    elseif #snap.black > 0 then
        return "Kill the black demons to unlock the boss"
    elseif #snap.lesserNC > 0 or #snap.blackNC > 0 then
        return "Waiting for demons to become attackable"
    end
    return "All minions gone - boss should unlock shortly"
end

-- Works out this world's flash mob stage and whether it is only estimated. What is loaded nearby is exact; otherwise
-- the countdown gives killed or incoming, and the time since the spawn estimates protected or attackable.
local function worldStage(localPhase)
    if localPhase ~= "none" then
        return localPhase, false
    end
    local secondsToSpawn = spawnIn()
    -- A kill seen nearby shows as killed until the next cycle's marker is due, then as incoming like any other world
    if bossKilledLocally and (secondsToSpawn == nil or secondsToSpawn > MARKER_LEAD_SECONDS) then
        return "killed", false
    end
    if secondsToSpawn ~= nil then
        if secondsToSpawn > MARKER_LEAD_SECONDS then
            return "killed", false
        elseif secondsToSpawn > 0 then
            return "marker", false
        elseif secondsToSpawn > -BOSS_SIPHON_SECONDS then
            return "protected", true
        end
        return "attackable", true
    end
    -- The countdown sits at 0 only while a boss is up, so a 0 without a spawn time (typical just after a world hop)
    -- means the demons have spawned but whether the boss is still protected is unknown. Without a location either, the
    -- boss is up somewhere this plugin cannot place until the world map is opened.
    if flashmobTime ~= nil and flashmobTime.value <= 0 then
        return varBoss ~= nil and "spawned" or "unlocated", false
    end
    if varBoss ~= nil then
        return "active", false
    end
    return "none", false
end

-- Headline wording for each stage of this world's flash mob
local STAGE_HEADLINES = {
    marker = "INCOMING",
    spawned = "SPAWNED",
    protected = "PROTECTED",
    attackable = "ATTACKABLE",
    killed = "BOSS KILLED",
    active = "ACTIVE",
}

-- Builds the timing line for this world: next marker and spawn after a kill, spawn countdown during the marker, and
-- time up, time to attackable, and time to despawn once spawned; nil if the spawn time is unknown
local function timingLine(stage)
    local secondsToSpawn = spawnIn()
    if secondsToSpawn == nil then
        return nil
    end
    local function minutes(seconds)
        return "~" .. math.ceil(math.max(0, seconds) / 60) .. " min"
    end
    if secondsToSpawn > MARKER_LEAD_SECONDS then
        return "Next marker in " .. minutes(secondsToSpawn - MARKER_LEAD_SECONDS) .. " | spawns in " .. minutes(secondsToSpawn)
    elseif secondsToSpawn > 0 then
        return "Spawns in " .. minutes(secondsToSpawn)
    end
    local parts = { "Up " .. math.floor(-secondsToSpawn / 60) .. " min" }
    local attackableIn = BOSS_SIPHON_SECONDS + secondsToSpawn
    if stage ~= "attackable" and attackableIn > 0 then
        table.insert(parts, "attackable in " .. minutes(attackableIn))
    end
    table.insert(parts, "despawns in " .. minutes(BOSS_LIFETIME_SECONDS + secondsToSpawn))
    return table.concat(parts, " | ")
end

-- Builds the single summary of this world's flash mob: stage, location and distance; boss name and faction; timing;
-- and, while standing at a protected boss, its minions and what to kill next
local function buildSummaryText(snap, localPhase)
    local stage, estimated = worldStage(localPhase)
    if stage == "none" then
        return "No flash mob on this world right now"
    elseif stage == "unlocated" then
        return "A boss is up, but its location is unknown"
            .. "<br>Open the world map and the location will be picked up automatically"
    end
    local lines = {}

    -- Stage and location, with the player's distance when on the same level; a kill leaves no location to show
    local headline = STAGE_HEADLINES[stage] .. (estimated and " (est.)" or "")
    if stage ~= "killed" then
        local spawn = currentSpawn or (varBoss and varBoss.spawn)
        local coord = localAnchorCoord or (varBoss and varBoss.coord)
        if spawn ~= nil then
            headline = headline .. " at " .. spawn.name
        elseif coord ~= nil then
            headline = headline .. " at unknown spawn " .. formatCoord(coord)
        end
        local pCoord = playerCoord()
        local dist = coord and pCoord and tileDistance(pCoord, coord)
        if dist ~= nil then
            headline = headline .. " - " .. dist .. " tiles away"
        end
    end
    table.insert(lines, headline)

    -- Boss name and faction, known once the boss has been seen up close this cycle
    if lastBossName ~= nil and stage ~= "killed" then
        local faction = bossFaction(lastBossName)
        table.insert(lines, lastBossName .. (faction ~= "" and (" (" .. faction .. ")") or ""))
    end

    local timing = timingLine(stage)
    if timing ~= nil then
        table.insert(lines, timing)
    elseif stage == "spawned" then
        table.insert(lines, "Spawn time unknown - the boss may still be protected")
    elseif localPhase ~= "none" then
        table.insert(lines, "Seen for " .. elapsedSeconds(phaseStartCycle) .. "s")
    end

    if localPhase == "protected" then
        table.insert(lines, "Imps " .. #snap.imp
            .. " | Lesser " .. #snap.lesser .. "/" .. (#snap.lesser + #snap.lesserNC)
            .. " | Black " .. #snap.black .. "/" .. (#snap.black + #snap.blackNC) .. " attackable")
        table.insert(lines, nextStepText(snap))
    end

    return table.concat(lines, "<br>")
end

-- Returns the location name for console messages, or a fallback if the spawn is unknown
local function spawnLabel()
    if currentSpawn ~= nil then
        return currentSpawn.name
    end
    return "unknown location"
end

-- Prints a console alert describing a local phase transition
local function announcePhaseChange(oldPhase, newPhase)
    local name = lastBossName or "Demon boss"
    if newPhase == "marker" then
        print("Flash mob marker spotted at " .. spawnLabel() .. " - boss incoming")
    elseif newPhase == "protected" then
        print(name .. " is spawning (protected) at " .. spawnLabel())
    elseif newPhase == "attackable" then
        print(name .. " is now ATTACKABLE at " .. spawnLabel())
    elseif newPhase == "none" then
        print("Flash mob ended or out of range (was " .. oldPhase .. ")")
    end
end

---------------------------------------------------------------------------
-- Kill tracking
-- A kill starts being collected when the attackable boss disappears near the player. Loot the player owns that
-- lands at the boss's position within KILL_WINDOW_SECONDS is that kill's drop, and proves the player took part; a
-- disappearance with no drop for the player (a despawn, or someone else's kill) is not counted.
---------------------------------------------------------------------------

-- Variable holding the game clock in minutes since 1970-01-01 UTC, used to timestamp kills
local VAR_CLOCK_MINUTES = "CLOCK_TIME_DATE_MINUTES"

-- Returns the game clock in minutes since 1970-01-01 UTC, or nil if it cannot be read
local function clockMinutes()
    local clockVar = findVar(VAR_CLOCK_MINUTES)
    local value = clockVar and clockVar.value
    return type(value) == "number" and value > 0 and value or nil
end

local MONTH_NAMES = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

-- Formats a game clock value as "Nov 30 02:32" in local time when the os library is available, otherwise in UTC
-- using a days-to-date conversion (Howard Hinnant's civil_from_days)
local function formatClock(minutes)
    if minutes == nil then
        return ""
    end
    local ok, text = pcall(function() return os.date("%b %d %H:%M", minutes * 60) end)
    if ok and type(text) == "string" then
        return text
    end

    local days = math.floor(minutes / 1440)
    local minuteOfDay = minutes - days * 1440
    local z = days + 719468
    local era = math.floor(z / 146097)
    local doe = z - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local day = doy - math.floor((153 * mp + 2) / 5) + 1
    local month = mp < 10 and mp + 3 or mp - 9
    return string.format("%s %02d %02d:%02d UTC", MONTH_NAMES[month], day,
        math.floor(minuteOfDay / 60), minuteOfDay % 60)
end

-- Adds owned loot to the kill being collected if it dropped near the boss, otherwise remembers it briefly in case
-- the boss's disappearance has not been seen yet. Loot is keyed by the item's config ID (as a string, for storage)
-- so the item can be shown as an icon later.
local function addOwnedLoot(itemID, name, count, coord)
    if pendingKill ~= nil then
        local dist = tileDistance(coord, pendingKill.coord)
        if dist ~= nil and dist <= LOOT_RANGE then
            local key = tostring(itemID)
            local entry = pendingKill.loot[key] or { name = name, count = 0 }
            entry.count = entry.count + count
            pendingKill.loot[key] = entry
            print("Loot for " .. pendingKill.boss .. ": " .. count .. "x " .. name)
            return
        end
    end
    table.insert(recentLoot, { id = itemID, name = name, count = count, coord = coord, cycle = serverCycle })
end

-- Starts collecting a kill for the attackable boss that just disappeared at coord, taking in any loot that already
-- dropped near it
local function startPendingKill(coord)
    pendingKill = {
        boss = lastBossName or "Demon boss",
        location = currentSpawn and currentSpawn.name or "Unknown",
        coord = coord,
        cycle = serverCycle,
        loot = {},
    }
    print("Boss gone near you - collecting kill and drops for " .. pendingKill.boss)

    local buffered = recentLoot
    recentLoot = {}
    for _, entry in ipairs(buffered) do
        if elapsedSeconds(entry.cycle) <= LOOT_BUFFER_SECONDS then
            addOwnedLoot(entry.id, entry.name, entry.count, entry.coord)
        end
    end
end

-- Saves the collected kill if it qualifies, once its collection window has closed
local function finishPendingKill()
    local kill = pendingKill
    pendingKill = nil

    if next(kill.loot) == nil then
        print("Not counted as your kill (no drop for you)")
        return
    end

    local prefix, suffix = bossTitle(kill.boss)
    table.insert(killLog.kills, {
        boss = kill.boss,
        prefix = prefix,
        suffix = suffix,
        location = kill.location,
        world = friendsListWorld,
        time = clockMinutes(),
        loot = kill.loot,
    })
    while #killLog.kills > MAX_KILL_LOG do
        table.remove(killLog.kills, 1)
    end
    PersistentDB:SetStructuredData("killLog", killLog)
    killsTabDirty = true
    print("Kill recorded: " .. kill.boss)
end

-- Takes a fresh snapshot, updates phase, name and location tracking, and redraws the world summary
local function refresh()
    local snap = takeSnapshot()
    local phase = determinePhase(snap)
    local anchor = anchorEntity(snap, phase)

    -- Keep the boss flavor name from whichever boss form is currently loaded, and the attackable boss's position,
    -- where its drop will land
    if #snap.boss > 0 then
        lastBossName = entityName(snap.boss[1], CFG.boss)
        lastBossCoord = snap.boss[1].coordGrid
    elseif #snap.bossNC > 0 then
        lastBossName = entityName(snap.bossNC[1], CFG.bossNC)
    end

    -- Lock in the spawn location the first time an anchor entity matches a known spawn
    if anchor ~= nil and currentSpawn == nil then
        currentSpawn = identifyLocation(anchor.coordGrid)
    end
    localAnchorCoord = anchor and anchor.coordGrid or nil

    -- The boss name and spawn are kept after walking away, so the summary still shows them; a kill or the next
    -- cycle clears them
    if phase ~= currentPhase then
        -- The attackable boss vanishing while the player is close is a likely kill; far away it just left view
        if currentPhase == "attackable" and phase == "none" and lastBossCoord ~= nil then
            local pCoord = playerCoord()
            local dist = pCoord and tileDistance(pCoord, lastBossCoord)
            if dist ~= nil and dist <= KILL_TRACK_RANGE then
                startPendingKill(lastBossCoord)
                bossKilledLocally = true
                lastReport = nil
            end
        end
        announcePhaseChange(currentPhase, phase)
        currentPhase = phase
        phaseStartCycle = serverCycle
    end

    setText(worldTitle, friendsListWorld and ("World " .. friendsListWorld) or "This world")
    setText(summaryText, buildSummaryText(snap, phase))
end

---------------------------------------------------------------------------
-- Variable tracking
---------------------------------------------------------------------------

-- Forgets the previous hourly cycle's spawn time, boss, and spawn location so the new cycle is reported fresh
local function startNewCycle()
    spawnSeenCycle = nil
    bossKilledLocally = false
    lastBossName = nil
    currentSpawn = nil
    lastReport = nil
end

-- Applies a boss location variable value; missing, -1, or placeholder values mark no active flash mob
local function handleBossLocationVar(value)
    local coord = toCoordGrid(value)

    if coord == nil then
        if varBoss ~= nil then
            local where = varBoss.spawn and varBoss.spawn.name or formatCoord(varBoss.coord)
            -- The world stays listed until its next cycle starts, so a cleared location is only logged
            print("Boss location var cleared at " .. where)
        end
        varBoss = nil
        return
    end

    -- The world map resends the same location repeatedly while open, so only a new location is logged
    local isNew = varBoss == nil or varBoss.coord:ToPacked() ~= coord:ToPacked()
    local spawn = identifyLocation(coord)
    varBoss = { coord = coord, spawn = spawn, cycle = serverCycle }
    if isNew then
        print("Boss location var: " .. formatCoord(coord) .. " -> " .. (spawn and spawn.name or "UNKNOWN - add this spawn"))
    end
end

-- Applies a countdown variable value, ignoring non-numeric values. The countdown always counts minutes to the next
-- spawn and sits at 0 while the boss is up. Killing the boss jumps it above 15 (time to the next spawn, including
-- the 15 minute marker); it entering 1-15 from 0 or from above 15 means the next cycle's marker has appeared.
local function handleFlashmobTimeVar(value)
    if type(value) ~= "number" then
        return
    end

    -- An unknown previous value counts as 0, since the countdown sits at 0 while the boss is up
    local previous = flashmobTime and flashmobTime.value or 0
    local markerMinutes = MARKER_LEAD_SECONDS / 60
    if value > markerMinutes and previous <= 0 then
        print("Flashmob countdown jumped to " .. value .. " - boss killed")
        startNewCycle()
        varBoss = nil
    elseif value > 0 and value <= markerMinutes and (previous <= 0 or previous > markerMinutes) then
        print("Flashmob countdown at " .. value .. " - new flash mob cycle")
        startNewCycle()
    elseif previous > 0 and value <= 0 then
        print("Flashmob countdown finished - demons spawned")
        spawnSeenCycle = serverCycle
    end

    flashmobTime = { value = value, cycle = serverCycle }
    print("Flashmob countdown: " .. value .. " min")
end

-- Reads the current values of both flash mob variables so an event already in progress is shown at load
local function readInitialVars()
    local locationVar = findVar(VAR_BOSS_LOCATION)
    if locationVar ~= nil then
        local value = locationVar.value
        print("Reading " .. VAR_BOSS_LOCATION .. " from " .. tostring(locationVar.typeName)
            .. ": raw value " .. tostring(value) .. " (" .. type(value) .. ")")
        handleBossLocationVar(value)
    else
        print("WARNING: could not read " .. VAR_BOSS_LOCATION .. " at startup - waiting for it to change")
    end

    local timeVar = findVar(VAR_FLASHMOB_TIME)
    if timeVar ~= nil then
        local value = timeVar.value
        print("Reading " .. VAR_FLASHMOB_TIME .. " from " .. tostring(timeVar.typeName)
            .. ": raw value " .. tostring(value) .. " (" .. type(value) .. ")")
        -- A 0 at load is kept too: it means a boss is up whose spawn this session did not see
        handleFlashmobTimeVar(value)
    else
        print("WARNING: could not read " .. VAR_FLASHMOB_TIME .. " at startup - waiting for it to change")
    end
end

-- Routes tracked variables to their handlers and logs all changes when debugging
local function onVarTransmit(event)
    local varName = event.var and event.var.configName or "?"

    if varName == VAR_BOSS_LOCATION then
        handleBossLocationVar(event.newValue)
        refresh()
    elseif varName == VAR_FLASHMOB_TIME then
        handleFlashmobTimeVar(event.newValue)
        refresh()
    end

    if DEBUG_LOG_VARS then
        print("VAR " .. tostring(varName) .. ": " .. tostring(event.oldValue) .. " -> " .. tostring(event.newValue))
    end
end

---------------------------------------------------------------------------
-- Finder server: sharing sightings and listing other worlds
---------------------------------------------------------------------------

-- Fetches the all-worlds list; declared here so reporting can trigger it, and defined further down
local pollAllWorlds

-- Requests still in flight, keyed by a running number so they are not garbage collected before completing
local activeRequests = {}
local nextRequestKey = 0

-- Returns true if the user has allowed web requests for this plugin
local function hasHttp()
    return Plugin.HasPermission(PluginPermissions.httpAccess)
end

-- Sends a GET (body nil) or POST to the finder server and calls onSuccess with the response text on a 200 reply
local function sendRequest(path, body, onSuccess, onFailure)
    nextRequestKey = nextRequestKey + 1
    local key = nextRequestKey
    local request = HTTPRequest.new(Plugin.urls.finder, path)
    activeRequests[key] = request

    local function onComplete(req)
        activeRequests[key] = nil
        if req.successful and req.responseCode == 200 then
            if onSuccess then onSuccess(req.data) end
            return
        end
        local reason
        if req.timedOut then
            reason = "timed out"
        elseif req.failed then
            reason = "error " .. tostring(req.errorCode) .. " " .. tostring(req.errorInfo)
        else
            reason = "HTTP " .. tostring(req.responseCode) .. " " .. tostring(req.data)
        end
        print("Finder request " .. path .. " failed: " .. reason)
        if onFailure then onFailure(reason) end
    end

    if body ~= nil then
        request:Post(body, onComplete)
    else
        request:Get(onComplete)
    end
end

-- The friends list title (interface FRIENDS2, component FRIENDS2__FRIENDS_TITLE), which shows the player's own world
-- as "Friends List<br>RuneScape 204"
local FRIENDS_INTERFACE = 550
local FRIENDS_TITLE_COMPONENT = 48

-- Reads the player's own world from the friends list title, or returns nil if the list is not loaded
local function readFriendsListWorld()
    local ok, text = pcall(function()
        local component = ui.Interfaces:GetComponent(FRIENDS_INTERFACE, FRIENDS_TITLE_COMPONENT)
        return component and component.content
    end)
    if not ok or type(text) ~= "string" then
        return nil
    end
    local world = tonumber(string.match(text, "RuneScape%s*(%d+)"))
    if world ~= nil and world >= 1 and world <= MAX_WORLD_NUMBER then
        return world
    end
    return nil
end

-- Returns the player's current world as read from the friends list, or nil if it is not known yet
local function currentWorld()
    return friendsListWorld
end

-- Builds the report fields for this world's flash mob from the best evidence available, or nil if there is none
local function buildReport()
    -- A boss that disappeared near the player, or a countdown beyond the marker time, means the boss was killed; the
    -- next cycle's location is not known until its marker appears, so nothing about the dead boss is sent. Without a
    -- seen spawn time the kill goes out with no time, and the server takes it from the spawn time it has stored.
    if bossKilledLocally or (flashmobTime ~= nil and flashmobTime.value * 60 > MARKER_LEAD_SECONDS) then
        return { location = "unknown", coord = -1, phase = "killed", boss = "", faction = "" }
    end

    -- The local sighting is the most precise phase. Otherwise a countdown at 0 with a location means the demons have
    -- spawned (protected or attackable unknown), and a running countdown or a location alone means a marker.
    local phase
    if currentPhase ~= "none" then
        phase = currentPhase
    elseif varBoss ~= nil and flashmobTime ~= nil and flashmobTime.value <= 0 then
        phase = "spawned"
    elseif varBoss ~= nil or (flashmobTime ~= nil and flashmobTime.value > 0) then
        phase = "marker"
    else
        return nil
    end

    local spawn = currentSpawn or (varBoss and varBoss.spawn)
    local coord = localAnchorCoord or (varBoss and varBoss.coord)

    return {
        location = spawn and spawn.id or "unknown",
        coord = coord and coord:ToPacked() or -1,
        phase = phase,
        boss = string.gsub(lastBossName or "", "|", ""),
        faction = bossFaction(lastBossName),
    }
end

-- Sends this world's sighting when it changes or the heartbeat is due
local function maybeReport()
    if not hasHttp() then
        return
    end
    local world = currentWorld()
    if world == nil then
        return
    end

    local report = buildReport()
    if report == nil then
        return
    end

    -- The boss position and exact timing are left out of the change check, so the boss walking around or the clock
    -- ticking does not trigger a report; whether the spawn time is known is included, so learning it is sent at once
    local secondsToSpawn = spawnIn()
    local key = table.concat({ world, report.location, report.phase, report.boss, report.faction,
        secondsToSpawn == nil and "?" or (secondsToSpawn > 0 and "before" or "after") }, "|")
    local heartbeatDue = lastReport ~= nil and elapsedSeconds(lastReport.cycle) >= REPORT_HEARTBEAT_SECONDS
    if lastReport ~= nil and lastReport.key == key and not heartbeatDue then
        return
    end

    lastReport = { key = key, cycle = serverCycle }
    local body = table.concat({ world, report.location, report.coord, report.phase, report.boss, report.faction,
        secondsToSpawn == nil and "" or tostring(secondsToSpawn) }, "|")
    -- Refetches the all-worlds list once the server has the report, so this world's change shows straight away
    sendRequest("/report", body, pollAllWorlds)
    print("Reported to finder: " .. body)
end

-- Parses the server's all-worlds reply into rows: { world, locationName, phase, prefix, suffix, faction, spawnIn },
-- where spawnIn is seconds until the spawn at the time of the fetch (negative once spawned) or nil if unknown
local function parseActive(body)
    local rows = {}
    for line in string.gmatch(body, "[^\n]+") do
        local f = {}
        for field in string.gmatch(line .. "|", "([^|]*)|") do
            table.insert(f, field)
        end
        if #f == 8 then
            local spawn = SPAWNS_BY_ID[f[2]]
            local prefix, suffix = bossTitle(f[5])
            table.insert(rows, {
                world = tonumber(f[1]),
                locationName = spawn and spawn.name or (f[2] == "unknown" and "Unknown" or f[2]),
                phase = f[4],
                prefix = prefix,
                suffix = suffix,
                faction = f[6],
                spawnIn = tonumber(f[7]),
            })
        end
    end
    return rows
end

-- Phase ordering used as the tie-breaker when sorting, most advanced first
local PHASE_SORT_RANK = { attackable = 3, protected = 2, marker = 1 }

-- Sorts rows by the current sort mode with unknown values last, then by most advanced phase, then by world
local function sortRows(rows)
    local field = sortMode == "prefix" and "prefix" or sortMode == "suffix" and "suffix" or "locationName"
    table.sort(rows, function(a, b)
        local va, vb = a[field], b[field]
        if va ~= vb then
            if va == nil then return false end
            if vb == nil then return true end
            return va < vb
        end
        local ra, rb = PHASE_SORT_RANK[a.phase] or 0, PHASE_SORT_RANK[b.phase] or 0
        if ra ~= rb then
            return ra > rb
        end
        return a.world < b.world
    end)
end

-- Marks the active sort button and re-sorts the current list, used at startup and when a sort button is pressed
local function applySortMode()
    for key, button in pairs(sortButtons) do
        button:SetActive(key == sortMode)
    end
    if allWorlds ~= nil then
        sortRows(allWorlds.rows)
    end
    worldsTableDirty = true
end

-- Switches the all-worlds sort mode, remembers it for next session, and redraws the list
local function setSortMode(key)
    sortMode = key
    PersistentDB:SetString("sortMode", key)
    applySortMode()
end

-- Returns true if a row's boss passes the prefix and suffix filters from the settings window
local function passesFilter(row)
    if row.prefix ~= nil and hiddenTitles.prefix[row.prefix] then
        return false
    end
    if row.suffix ~= nil and hiddenTitles.suffix[row.suffix] then
        return false
    end
    return true
end

-- Display labels for each phase in the table
local PHASE_LABELS = {
    marker = "Incoming", spawned = "Spawned", protected = "Protected", attackable = "ATTACKABLE", killed = "Killed",
}

-- Returns a row's phase label. Rows are reported less often than they change, so anything short of a sighting of the
-- attackable boss follows the clock: killed until the next marker is due, incoming until the spawn, protected while
-- the boss siphons its demons, then attackable once that would have finished without interference.
local function rowPhaseLabel(row, secondsToSpawn)
    -- A killed world with no next spawn time yet stays "Killed"; with one, the clock below shows it as killed until the
    -- next cycle's marker is due (15 minutes before the spawn) and as incoming after that
    if row.phase == "killed" and secondsToSpawn == nil then
        return "Killed"
    end
    if row.phase ~= "attackable" and secondsToSpawn ~= nil then
        if secondsToSpawn > MARKER_LEAD_SECONDS then
            return "Killed"
        elseif secondsToSpawn > 0 then
            return "Incoming"
        elseif secondsToSpawn > -BOSS_SIPHON_SECONDS then
            return "Protected"
        end
        return "ATTACKABLE"
    end
    return PHASE_LABELS[row.phase] or row.phase
end

-- Returns a row's timing text: minutes until the spawn, then minutes until the boss despawns, or blank if unknown
local function rowTimeLabel(secondsToSpawn)
    if secondsToSpawn == nil then
        return ""
    end
    if secondsToSpawn > 0 then
        return "spawns " .. math.ceil(secondsToSpawn / 60) .. "m"
    end
    return "gone in " .. math.ceil(math.max(0, BOSS_LIFETIME_SECONDS + secondsToSpawn) / 60) .. "m"
end

-- Rebuilds the table rows from the latest server list, applying the filters and the current sort order
local function refreshWorldsTable()
    worldsTableDirty = false
    if worldsTable == nil then
        return
    end
    local world = currentWorld()
    local sinceFetch = allWorlds and elapsedSeconds(allWorlds.cycle) or 0
    local rows = {}
    for _, row in ipairs(allWorlds and allWorlds.rows or {}) do
        if passesFilter(row) then
            local secondsToSpawn = row.spawnIn and (row.spawnIn - sinceFetch)
            table.insert(rows, {
                world = tostring(row.world) .. (row.world == world and " (you)" or ""),
                location = row.locationName,
                prefix = row.prefix or "?",
                suffix = row.suffix or "?",
                phase = rowPhaseLabel(row, secondsToSpawn),
                time = rowTimeLabel(secondsToSpawn),
            })
        end
    end
    worldsTable:SetRows(rows, true)
end

-- Builds the line above the table: when the list was updated, how many rows the filters hide, and any problem
local function buildStatusText()
    if not hasHttp() then
        return "Allow the httpAccess permission to share sightings and see other worlds"
    end
    if allWorlds == nil then
        return allWorldsError and ("Could not reach finder server (" .. allWorldsError .. ")") or "Loading other worlds..."
    end

    local hiddenCount = 0
    for _, row in ipairs(allWorlds.rows) do
        if not passesFilter(row) then
            hiddenCount = hiddenCount + 1
        end
    end

    local status = "Other worlds - updated " .. elapsedSeconds(allWorlds.cycle) .. "s ago"
    if hiddenCount > 0 then
        status = status .. ", " .. hiddenCount .. " hidden by filters"
    end
    if friendsListWorld ~= nil then
        status = status .. "<br>Sharing as world " .. friendsListWorld
    else
        status = status .. "<br>World unknown - open your friends list so your sightings can be shared"
    end
    return status
end

-- Fetches the all-worlds list from the server and marks the table for redrawing when it arrives
function pollAllWorlds()
    if not hasHttp() then
        return
    end
    lastPollCycle = serverCycle
    sendRequest("/active", nil, function(body)
        local rows = parseActive(body)
        sortRows(rows)
        allWorlds = { rows = rows, cycle = serverCycle }
        allWorldsError = nil
        worldsTableDirty = true
    end, function(reason)
        allWorldsError = reason
    end)
end

-- Fetches the all-worlds list when the poll interval has passed
-- Notes mouse or player movement as activity, so polling can stop while the client sits idle
local function trackActivity()
    local ok, mouse = pcall(Mouse.GetPosition)
    local mouseKey = ok and mouse and (tostring(mouse.x) .. "," .. tostring(mouse.y)) or nil
    local pCoord = playerCoord()
    local playerKey = pCoord and formatCoord(pCoord) or nil
    if mouseKey ~= lastMouseKey or playerKey ~= lastPlayerKey then
        lastMouseKey, lastPlayerKey = mouseKey, playerKey
        lastActivityCycle = serverCycle
    end
end

-- Returns true if the worlds list is worth fetching: in game, not idle, and the Finder tab of the window showing
local function wantsWorldsList()
    if currentGameState ~= 30 or elapsedSeconds(lastActivityCycle) >= IDLE_STOP_SECONDS then
        return false
    end
    if finderWindow == nil or finderWindow.root.hidden == true then
        return false
    end
    return tabs == nil or tabs:GetActiveIndex() == 1
end

-- Fetches the all-worlds list when it is wanted and this poll's interval has passed, then picks the next interval
local function maybePoll()
    if not wantsWorldsList() then
        return
    end
    if lastPollCycle == nil or elapsedSeconds(lastPollCycle) >= nextPollDelay then
        nextPollDelay = POLL_INTERVAL_SECONDS + math.random(0, POLL_JITTER_SECONDS)
        pollAllWorlds()
    end
end

---------------------------------------------------------------------------
-- Settings window: prefix and suffix filters
---------------------------------------------------------------------------

-- Saves the filters for next session and redraws the all-worlds list with them applied
local function saveFilters()
    PersistentDB:SetStructuredData("hiddenTitles", hiddenTitles)
    worldsTableDirty = true
end

-- Adds a column heading to the settings window
local function addSettingsHeading(parent, label, x, y, h)
    local heading = ui.Text.new(parent)
    heading:SetSize(0,0,0.5,h)
    heading:SetPos(0,0,x,y)
    heading.content = label
    heading.font = id.Font.MUSEO_SANS_15PT_REGULAR
end

-- Adds a tickable filter to the settings window; ticked means shown, and onChange receives the new ticked state
local function addFilterCheck(parent, label, x, y, h, ticked, onChange)
    local check = ui.Check.new(parent)
    check.stylesheetID = id.StyleSheet.CHECKBOX_DEFAULT_LEFT_ALIGNED
    check:SetSize(0,0,0.5,h)
    check:SetPos(0,0,x,y)
    check.label = label
    check.alignment = ui.CheckAlignMode.LEFT
    check.value = ticked
    check:Subscribe(ui.Hook.ONBUTTONPRESSED, function()
        onChange(check.value)
    end)
end

-- Fills the plugin's settings or content window with prefixes on the left and suffixes on the right, ticked when shown
local function onFilterLayerReady(event)
    local layer = event.component

    -- One row per word in the longer column, plus the headings
    local rowCount = math.max(#BOSS_PREFIXES, #BOSS_SUFFIXES) + 1
    local rowH = 1.0 / rowCount

    addSettingsHeading(layer, "Show prefixes", 0.0, 0.0, rowH)
    for i, word in ipairs(BOSS_PREFIXES) do
        addFilterCheck(layer, word, 0.0, i * rowH, rowH, not hiddenTitles.prefix[word], function(ticked)
            hiddenTitles.prefix[word] = (not ticked) or nil
            saveFilters()
        end)
    end

    addSettingsHeading(layer, "Show suffixes", 0.5, 0.0, rowH)
    for i, word in ipairs(BOSS_SUFFIXES) do
        addFilterCheck(layer, word, 0.5, i * rowH, rowH, not hiddenTitles.suffix[word], function(ticked)
            hiddenTitles.suffix[word] = (not ticked) or nil
            saveFilters()
        end)
    end
end

---------------------------------------------------------------------------
-- Finder window
---------------------------------------------------------------------------

-- Last window position, size, and table position applied by fitWindowLayout, used to skip work when nothing moved
local lastLayoutKey = nil

-- Stretches the active tab's last table to fill the window below the other rows, widens every table to the window,
-- and remembers the window's position and size. PrettyUI has no resize callback, so this runs every server cycle
-- and returns early when nothing has changed. Positions are absolute because the tables sit inside tab pages.
local function fitWindowLayout()
    if finderWindow == nil or tabs == nil or worldsTable == nil or dropsTable == nil or scrollsTable == nil then
        return
    end
    local activeTab = tabs:GetActiveIndex()
    local fillTable = ({ worldsTable, dropsTable, scrollsTable })[activeTab] or worldsTable
    local root, viewport = finderWindow.root, finderWindow.viewport

    local key = table.concat({ root.x, root.y, root.width, root.height, viewport.width, viewport.height,
        tabs.root.y, fillTable.root.y, activeTab }, ",")
    if key == lastLayoutKey then
        return
    end
    lastLayoutKey = key

    -- The tab group is created at PrettyUI's fixed default height and clips its pages to it, so it is stretched to
    -- the bottom of the window first; its pages start below the tab strip, at tabs.content.y
    local tabsHeight = viewport.height - tabs.root.y
    tabs.root:SetHeight(tabsHeight)

    -- The active page's table then fills the page below the rows above it
    local width = viewport.width - 2 * WINDOW_PADDING
    for _, t in ipairs({ worldsTable, dropsTable, scrollsTable }) do
        t:SetSize(width, nil)
    end
    local height = math.max(TABLE_MIN_HEIGHT, tabsHeight - tabs.content.y - fillTable.root.y - WINDOW_PADDING)
    fillTable:SetSize(width, height)
    print("Layout: window content " .. viewport.width .. "x" .. viewport.height .. ", tabs height " .. tabsHeight
        .. ", table height " .. height)
    PersistentDB:SetStructuredData("windowRect", { x = root.x, y = root.y, width = root.width, height = root.height })
end

---------------------------------------------------------------------------
-- Item values
-- Grand Exchange prices come from the GE Price Library (gepl), a shared plugin that caches the RuneScape Wiki's
-- real-time prices for every plugin using it; the plugin API itself only exposes the player's own offers. Items
-- it has no price for, such as coins, fall back to the item's store value.
---------------------------------------------------------------------------

-- True once the price library has loaded its prices, so the My kills tab is redrawn with them once
local gePricesReady = false

-- Returns an item's Grand Exchange price, the midpoint of the latest instant-buy and instant-sell prices, or nil if
-- the price library has none for that exact ID
local function geLatestPrice(itemID)
    local ok, latest = pcall(gepl.getLatest, itemID)
    if ok and latest ~= nil then
        local high, low = latest.high, latest.low
        return (high and low) and math.floor((high + low) / 2) or high or low
    end
    return nil
end

-- Returns an item's display name, or nil if the ID is not a valid item
local function itemName(itemID)
    local ok, name = pcall(function() return config.Obj.FromID(itemID).name end)
    return ok and name or nil
end

-- Returns an item's value per unit and whether it is a Grand Exchange price (false means the store value fallback).
-- Noted drops (such as 10x Grimy lantadyme) have their own ID with no price; a note's ID is its item's ID + 1 with
-- the same name, so an unpriced item takes the price of the ID below it when the names match.
local function itemUnitValue(itemID)
    local price = geLatestPrice(itemID)
    if price == nil then
        local name = itemName(itemID)
        if name ~= nil and itemName(itemID - 1) == name then
            price = geLatestPrice(itemID - 1)
        end
    end
    if price ~= nil then
        return price, true
    end
    local costOk, cost = pcall(function() return config.Obj.FromID(itemID).cost end)
    return (costOk and type(cost) == "number") and cost or 0, false
end

-- Marks the My kills tab for redrawing the first time the price library reports its prices are loaded
local function checkPricesReady()
    if gePricesReady then
        return
    end
    local ok, ready = pcall(gepl.isReady, "latest")
    if ok and ready then
        gePricesReady = true
        killsTabDirty = true
        print("Grand Exchange prices loaded")
    end
end

-- Formats a gold amount compactly: 950, 53.9K, 1.25M, 2.10B
local function formatGp(amount)
    if amount >= 1e9 then
        return string.format("%.2fB", amount / 1e9)
    elseif amount >= 1e6 then
        return string.format("%.2fM", amount / 1e6)
    elseif amount >= 1e4 then
        return string.format("%.1fK", amount / 1e3)
    end
    return tostring(math.floor(amount))
end

-- Returns one kill's loot as a list of { id, name, count }, reading both the current format (keyed by item ID) and
-- the older name-keyed format, whose entries have no ID
local function killLootEntries(kill)
    local entries = {}
    for key, value in pairs(kill.loot or {}) do
        if type(value) == "table" then
            table.insert(entries, { id = tonumber(key), name = value.name, count = value.count })
        else
            table.insert(entries, { id = nil, name = key, count = value })
        end
    end
    return entries
end

-- Returns the total value of one kill's loot; items saved without an ID have no known value
local function killValue(kill)
    local total = 0
    for _, entry in ipairs(killLootEntries(kill)) do
        if entry.id ~= nil then
            total = total + entry.count * itemUnitValue(entry.id)
        end
    end
    return total
end

-- Fills the loot grid with every item dropped across all tracked kills, most valuable total first, with a tooltip
-- showing the value; items saved without an ID cannot be shown as icons and are left out
local function refreshLootGrid(kills)
    local totals, names, order = {}, {}, {}
    for _, kill in ipairs(kills) do
        for _, entry in ipairs(killLootEntries(kill)) do
            if entry.id ~= nil then
                if totals[entry.id] == nil then
                    totals[entry.id] = 0
                    names[entry.id] = entry.name
                    table.insert(order, entry.id)
                end
                totals[entry.id] = totals[entry.id] + entry.count
            end
        end
    end
    local values = {}
    for _, itemID in ipairs(order) do
        values[itemID] = totals[itemID] * itemUnitValue(itemID)
    end
    table.sort(order, function(a, b)
        if values[a] ~= values[b] then
            return values[a] > values[b]
        end
        return totals[a] > totals[b]
    end)

    local objects = {}
    for index, itemID in ipairs(order) do
        if index > LOOT_GRID_COLUMNS * LOOT_GRID_ROWS then
            break
        end
        local ok, obj = pcall(config.Obj.FromID, itemID)
        if ok and obj ~= nil then
            local unit, isGE = itemUnitValue(itemID)
            local tooltip = (names[itemID] or obj.name) .. ": " .. totals[itemID] .. " x " .. formatGp(unit)
                .. " = " .. formatGp(values[itemID]) .. " gp" .. (isGE and "" or " (store value)")
            objects[index] = { object = obj, quantity = totals[itemID], tooltip = tooltip }
        end
    end
    lootGrid:SetObjects(objects)
end

-- Rebuilds the My kills tab from the saved kill log: totals, kills per prefix and suffix, all drops as item boxes,
-- and each kill
local function refreshKillsTab()
    killsTabDirty = false
    if killsText == nil or dropsTable == nil or lootGrid == nil then
        return
    end
    local kills = killLog.kills

    -- Kills per prefix and per suffix, as compact "Word N" lists
    local prefixCounts, suffixCounts = {}, {}
    for _, kill in ipairs(kills) do
        if kill.prefix ~= nil then prefixCounts[kill.prefix] = (prefixCounts[kill.prefix] or 0) + 1 end
        if kill.suffix ~= nil then suffixCounts[kill.suffix] = (suffixCounts[kill.suffix] or 0) + 1 end
    end
    local function countList(words, counts)
        local parts = {}
        for _, word in ipairs(words) do
            table.insert(parts, word .. " " .. (counts[word] or 0))
        end
        return table.concat(parts, " | ")
    end

    refreshLootGrid(kills)

    -- Newest kill first, with the value of its drops
    local killRows, totalValue = {}, 0
    for i = #kills, 1, -1 do
        local kill = kills[i]
        local value = killValue(kill)
        totalValue = totalValue + value
        table.insert(killRows, {
            boss = kill.boss,
            location = kill.location or "",
            time = formatClock(kill.time),
            world = kill.world and tostring(kill.world) or "",
            value = formatGp(value),
        })
    end
    dropsTable:SetRows(killRows, true)

    setText(killsText, "Kills tracked: " .. #kills .. " | drops worth " .. formatGp(totalValue) .. " gp"
        .. " (a kill counts when the boss drops loot for you)"
        .. "<br>Prefixes: " .. countList(BOSS_PREFIXES, prefixCounts)
        .. "<br>Suffixes: " .. countList(BOSS_SUFFIXES, suffixCounts))
end

---------------------------------------------------------------------------
-- Title scrolls
-- Each boss can drop a title scroll for its prefix or its suffix. Every player's tracked kills are sent to the finder
-- server, which pools kills and scroll drops per title; the drop rate is pooled scrolls over pooled kills.
---------------------------------------------------------------------------

-- Returns the titles whose scrolls are in a kill's loot. A scroll is any item named with "scroll" and the title as
-- a whole word; only the boss's own prefix and suffix count, since those are the only scrolls it can drop.
local function killScrollTitles(kill)
    local titles = {}
    for _, entry in ipairs(killLootEntries(kill)) do
        local lower = string.lower(entry.name or "")
        if string.find(lower, "scroll", 1, true) then
            for _, title in ipairs({ kill.prefix, kill.suffix }) do
                if title ~= nil and string.find(" " .. lower .. " ", "[^%a]" .. string.lower(title) .. "[^%a]") then
                    table.insert(titles, title)
                end
            end
        end
    end
    return titles
end

-- Fetches the pooled drop rates from the finder server and marks the Title scrolls tab for redrawing
local function fetchDropRates()
    if not hasHttp() then
        return
    end
    lastDropRatePoll = serverCycle
    sendRequest("/droprates", nil, function(body)
        local rates = {}
        for title, kills, drops in string.gmatch(body, "(%a+)|(%d+)|(%d+)") do
            rates[title] = { kills = tonumber(kills), drops = tonumber(drops) }
        end
        dropRates = rates
        killsTabDirty = true
    end)
end

-- Sends the oldest tracked kill not yet sent to the finder server, one at a time; kills without a recognised prefix
-- and suffix cannot be pooled and are marked sent without sending
local function maybeReportKill()
    if killReportActive or serverCycle < killReportRetryAt or not hasHttp() then
        return
    end
    for _, kill in ipairs(killLog.kills) do
        if not kill.reported then
            if kill.prefix == nil or kill.suffix == nil then
                kill.reported = true
                PersistentDB:SetStructuredData("killLog", killLog)
            else
                killReportActive = true
                local body = kill.prefix .. "|" .. kill.suffix .. "|" .. table.concat(killScrollTitles(kill), ",")
                sendRequest("/kill", body, function()
                    killReportActive = false
                    kill.reported = true
                    PersistentDB:SetStructuredData("killLog", killLog)
                    print("Kill sent for drop rates: " .. body)
                    fetchDropRates()
                end, function()
                    killReportActive = false
                    killReportRetryAt = serverCycle + KILL_REPORT_RETRY_SECONDS / SECONDS_PER_SERVER_CYCLE
                end)
                return
            end
        end
    end
end

-- Formats a drop rate as "1/45 (12 / 540)", or "0 / 540" before any scroll has dropped
local function formatDropRate(kills, drops)
    if kills == nil or kills == 0 then
        return "no kills yet"
    elseif drops == 0 then
        return "0 / " .. kills
    end
    return "1/" .. math.floor(kills / drops + 0.5) .. " (" .. drops .. " / " .. kills .. ")"
end

-- Rebuilds the Title scrolls tab: for each title, the player's kills and scrolls and the pooled drop rate
local function refreshScrollsTab()
    if scrollsTable == nil then
        return
    end
    local myKills, myScrolls = {}, {}
    for _, kill in ipairs(killLog.kills) do
        for _, title in ipairs({ kill.prefix, kill.suffix }) do
            myKills[title] = (myKills[title] or 0) + 1
        end
        for _, title in ipairs(killScrollTitles(kill)) do
            myScrolls[title] = (myScrolls[title] or 0) + 1
        end
    end

    local rows = {}
    local function addRows(words, kind)
        for _, title in ipairs(words) do
            local pooled = dropRates and dropRates[title]
            table.insert(rows, {
                title = title,
                kind = kind,
                kills = tostring(myKills[title] or 0),
                scrolls = tostring(myScrolls[title] or 0),
                rate = dropRates == nil and "loading..." or formatDropRate(pooled and pooled.kills, pooled and pooled.drops or 0),
            })
        end
    end
    addRows(BOSS_PREFIXES, "Prefix")
    addRows(BOSS_SUFFIXES, "Suffix")
    scrollsTable:SetRows(rows, true)
end

-- Records loot dropped for the player: a new item stack, or an existing stack growing
local function onObjStackAdded(event)
    if event.isOwner and event.objType ~= nil then
        addOwnedLoot(event.objType.id, event.objType.name, event.count, event.objStackEntity.coordGrid)
    end
end

local function onObjStackChanged(event)
    if event.isOwner and event.objType ~= nil and event.newCount > event.oldCount then
        addOwnedLoot(event.objType.id, event.objType.name, event.newCount - event.oldCount,
            event.objStackEntity.coordGrid)
    end
end

---------------------------------------------------------------------------
-- Event wiring
---------------------------------------------------------------------------

-- Returns true if the entity matches any flash mob config, directly or as a MultiNPC parent
local function isFlashMobEntity(npc)
    for _, cfg in pairs(CFG) do
        if npc.configID == cfg.id or (npc.isMultiNPC and npc.parentConfigID == cfg.id) then
            return true
        end
    end
    return false
end

-- Refreshes immediately when a flash mob NPC enters or leaves the loaded area
local function onFlashMobEntityChanged(event)
    if isFlashMobEntity(event.npcEntity) then
        refresh()
    end
end

-- Server cycles between reads of the friends list for the player's world (about every 3 seconds)
local FRIENDS_READ_INTERVAL_CYCLES = 5

-- Rereads the player's world from the friends list, forcing a fresh report when it changes
local function updateFriendsListWorld()
    local world = readFriendsListWorld()
    if world ~= friendsListWorld then
        friendsListWorld = world
        lastReport = nil
        worldsTableDirty = true
        print("World from friends list: " .. tostring(world))
    end
end

-- Runs each server cycle to catch MultiNPC config swaps, keep timers current, and talk to the finder server
local function onServerLogic()
    serverCycle = serverCycle + 1
    trackActivity()
    if serverCycle % FRIENDS_READ_INTERVAL_CYCLES == 0 then
        updateFriendsListWorld()
    end
    refresh()
    maybeReport()
    maybePoll()
    setText(statusText, buildStatusText())
    if worldsTableDirty then
        refreshWorldsTable()
    end

    if pendingKill ~= nil and elapsedSeconds(pendingKill.cycle) >= KILL_WINDOW_SECONDS then
        finishPendingKill()
    end
    checkPricesReady()
    maybeReportKill()
    -- Drop rates change slowly, so they are only fetched while the Title scrolls tab is open (and once at load)
    local scrollsTabOpen = tabs ~= nil and tabs:GetActiveIndex() == 3
    if lastDropRatePoll == nil
        or (scrollsTabOpen and elapsedSeconds(lastDropRatePoll) >= DROP_RATE_POLL_SECONDS) then
        fetchDropRates()
    end
    if killsTabDirty then
        refreshKillsTab()
        refreshScrollsTab()
    end
    fitWindowLayout()
end

-- Rescans loaded NPCs, rereads the world from the friends list, and refetches the all-worlds list straight away; also
-- prints the player's position in the spawn list's coordinate format so new spawn locations can be measured
local function onRescanPressed()
    local pCoord = playerCoord()
    if pCoord ~= nil then
        print("Your position: " .. formatCoord(pCoord))
    end
    updateFriendsListWorld()
    refresh()
    pollAllWorlds()
end

-- Game states that mean the player has left the current world (LOGINSCREEN, LOBBY, SWITCH_WORLD), using their documented values
local LEAVE_WORLD_STATES = { [10] = true, [20] = true, [37] = true }

-- Game state for being in the game world, using its documented value
local GAME_STATE_IN_GAME = 30

-- Clears the previous world's flash mob info when the player hops or logs out; ordinary loading screens keep it.
-- On arriving in a new world the variables are re-read, since a value equal to the old world's may not be resent.
local function onGameStateChanged(event)
    currentGameState = event.newState
    if LEAVE_WORLD_STATES[event.newState] then
        print("Game state: " .. tostring(event.oldState) .. " -> " .. tostring(event.newState) .. " - clearing world info")
        resetWorldState()
        refresh()
    elseif event.newState == GAME_STATE_IN_GAME and flashmobTime == nil then
        readInitialVars()
        refresh()
    end
end

-- Creates the finder window at its remembered position and size, or at the default size near the right of the screen
local function buildWindow()
    local gameArea = ui.Interfaces:GetComponent(id.Component.TOPLEVEL_V2__GAME_AREA)
    local saved = PersistentDB:GetStructuredData("windowRect")

    local options = {
        categoryID = "auto",
        title = "Demon Flash Mob Finder",
        width = saved and saved.width or WINDOW_DEFAULT_WIDTH,
        height = saved and saved.height or WINDOW_DEFAULT_HEIGHT,
        resizable = true,
        minWidth = WINDOW_MIN_WIDTH,
        minHeight = WINDOW_MIN_HEIGHT,
        scrollable = false,
    }
    if saved ~= nil then
        options.x, options.y = saved.x, saved.y
    else
        options.x, options.y = -(WINDOW_DEFAULT_WIDTH + 40), 0
        options.xAnchor, options.yAnchor = 1.0, 0.15
    end
    finderWindow = prettyui.Window.new(gameArea, options)

    -- This world's flash mob, shown above both tabs
    worldTitle = finderWindow:AddTitle("This world")
    summaryText = finderWindow:AddText("No flash mob on this world right now")

    -- The tab strip doubles as the separator; tables size themselves to the window rather than scrolling the page
    tabs = finderWindow:AddTabs({ { text = "Finder" }, { text = "My kills" }, { text = "Title scrolls" } }, {
        scrollable = false,
        -- Switching to a tab refreshes its server data straight away if the last fetch is more than a little old
        onChange = function(_, index)
            lastLayoutKey = nil
            if index == 1 and (lastPollCycle == nil or elapsedSeconds(lastPollCycle) >= POLL_JITTER_SECONDS) then
                pollAllWorlds()
            elseif index == 3 and (lastDropRatePoll == nil or elapsedSeconds(lastDropRatePoll) >= 60) then
                fetchDropRates()
            end
        end,
    })
    local finderPage, killsPage, scrollsPage = tabs:GetPage(1), tabs:GetPage(2), tabs:GetPage(3)
    local tableWidth = WINDOW_DEFAULT_WIDTH - 2 * WINDOW_PADDING

    -- Title scrolls tab: an explanation, then one row per title with the pooled drop rate
    scrollsPage:AddText("Drop rates are pooled from every player's tracked kills: scrolls received over kills of a"
        .. " boss with that prefix or suffix.")
    scrollsTable = scrollsPage:AddTable({
        width = tableWidth,
        height = TABLE_MIN_HEIGHT,
        rowHeight = 26,
        stretch = true,
        columns = {
            { key = "title",   label = "Title",        width = 110 },
            { key = "kind",    label = "Type",         width = 70 },
            { key = "kills",   label = "Your kills",   width = 85 },
            { key = "scrolls", label = "Your scrolls", width = 95 },
            { key = "rate",    label = "Drop rate (all players)", width = 190 },
        },
    })

    -- Finder tab: Rescan and the sort buttons on one row, the status line, then the worlds table
    finderPage:AddSimpleButton("Rescan", onRescanPressed)
    for _, mode in ipairs(SORT_MODES) do
        sortButtons[mode.key] = finderPage:AddSimpleButton("Sort: " .. mode.label, function()
            setSortMode(mode.key)
        end, { inline = true, toggleable = true })
    end

    statusText = finderPage:AddText("Loading other worlds...")

    -- My kills tab: totals and kills per prefix and suffix as text, all drops as item boxes, then each kill
    killsText = killsPage:AddText("Kills tracked: 0")
    killsPage:AddText("Total drops")
    lootGrid = killsPage:AddItemGrid({}, {
        columns = LOOT_GRID_COLUMNS,
        rows = LOOT_GRID_ROWS,
        tooltip = true,
    })
    dropsTable = killsPage:AddTable({
        width = tableWidth,
        height = TABLE_MIN_HEIGHT,
        rowHeight = 26,
        stretch = true,
        emptyText = "No kills tracked yet",
        columns = {
            { key = "time",     label = "When",     width = 120 },
            { key = "value",    label = "Value",    width = 80 },
            { key = "boss",     label = "Boss",     width = 250 },
            { key = "location", label = "Location", width = 190 },
            { key = "world",    label = "World",    width = 70 },
        },
    })

    worldsTable = finderPage:AddTable({
        width = tableWidth,
        height = TABLE_MIN_HEIGHT,
        rowHeight = 26,
        stretch = true,
        emptyText = "No flash mobs to show",
        columns = {
            { key = "world",    label = "World",    width = 70 },
            { key = "location", label = "Location", width = 150 },
            { key = "prefix",   label = "Prefix",   width = 90 },
            { key = "suffix",   label = "Suffix",   width = 90 },
            { key = "phase",    label = "Phase",    width = 90 },
            { key = "time",     label = "Time",     width = 80 },
        },
    })
end

-- Opens the plugin's ribbon content: brings back the finder window if it was closed, and shows the filters
local function onContentLayerReady(event)
    if finderWindow ~= nil then
        finderWindow:Show()
    end
    onFilterLayerReady(event)
end

-- Removes the finder window when the plugin is disabled or reloaded, as PrettyUI expects
function PluginShutdown()
    if finderWindow ~= nil then
        finderWindow:Destroy()
        finderWindow = nil
    end
end

-- Event subscriptions; reusing the same reference names replaces older subscriptions on reload
Event.NPCEntityAdded.Subscribe("flashMobAdded", onFlashMobEntityChanged)
Event.NPCEntityRemoved.Subscribe("flashMobRemoved", onFlashMobEntityChanged)
Event.ServerLogic.Subscribe("flashMobTick", onServerLogic)
Event.VarTransmit.Subscribe("flashMobVars", onVarTransmit)
Event.GameStateChanged.Subscribe("flashMobWorldHop", onGameStateChanged)
Event.SettingsLayerReady.Subscribe("flashMobSettings", onFilterLayerReady)
Event.ContentLayerReady.Subscribe("flashMobContent", onContentLayerReady)
Event.ObjStackEntityAdded.Subscribe("flashMobLootAdded", onObjStackAdded)
Event.ObjStackEntityChanged.Subscribe("flashMobLootChanged", onObjStackChanged)

if not hasHttp() then
    print("WARNING: httpAccess not granted - sightings will not be shared or fetched")
end

-- Creates the finder window and highlights the remembered sort mode; a failure is printed, since everything else
-- keeps running and the window would otherwise just be missing parts
local windowOk, windowError = pcall(buildWindow)
if not windowOk then
    print("ERROR building the finder window: " .. tostring(windowError))
end
applySortMode()

-- Reads variables already set before the plugin loaded, then draws the initial state and fetches other worlds
readInitialVars()
refresh()
pollAllWorlds()