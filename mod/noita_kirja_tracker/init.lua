-- Noita Kirja Tracker
-- Reads where your character is and sends it to your group's Noita Kirja map,
-- plus what killed you when you die and the counters of the game's own run statistics
-- (monsters killed, gold...) for the group's weekly recap.
-- It does not change anything in the game.
--
-- How: every second (while moving) the recent positions are written to a small file in this
-- folder and Windows' built-in curl.exe posts it, hidden, without blocking the game.

local DIR = "mods/noita_kirja_tracker/"
local SAMPLE_FRAMES = 20     -- look at the position 3 times per second
local SEND_SECONDS = 1       -- send at most every second while moving
local HEARTBEAT_SECONDS = 30 -- send the position every 30 s even when standing still
local ANSWER_TIMEOUT = 12    -- a send without answer after this is considered failed
local LOST_AFTER = 90        -- no successful send for this long = "connection lost" message
local MIN_MOVE = 48          -- world px between two recorded points
local MAX_POINTS = 300
local SLOTS = 4             -- sends that may wait for an answer at the same time

local cfg = nil
local ready = false
local tried = false
local problem = nil
local WORK = DIR           -- where temp files go (replaced by %TEMP% when available)
local connected = false    -- currently getting good answers
local ever_connected = false
local reported = {}        -- error messages already shown
local slots = {}           -- [n] = { at = os.time(), pts = {...} } sends waiting for an answer
local last_ok = nil        -- os.time() of the last good answer
local retry_at = 0         -- os.time() before which we do not try again after a local failure
local ffi, CreateProcessA, CloseHandle

local points = {}
local last_x, last_y = nil, nil
local last_send = -100000

-- Wall clock in seconds. The frame counter can restart (death, new run, multiplayer
-- resync), which used to freeze the tracker until it caught up again.
local function now() return os.time() end

local function say(msg)
  GamePrint("Noita Kirja: " .. msg)
  pcall(function()
    local f = io.open(WORK .. "noita_kirja_log.txt", "a")
    if f then f:write(os.date("%H:%M:%S ") .. msg .. "\n"); f:close() end
  end)
end

local log_lines = 0
local function log(msg)
  if log_lines > 400 then return end -- keep the file small
  log_lines = log_lines + 1
  pcall(function()
    local f = io.open(WORK .. "noita_kirja_log.txt", "a")
    if f then f:write(os.date("%H:%M:%S ") .. msg .. "\n"); f:close() end
  end)
end

-- Id of the current run, so the site can show "what I covered in this run" and its time.
-- Stored in the run's own save: continuing a run keeps it, a new game gets a new one.
-- A run continued another day may come without it (Entangled Worlds: a player who joins
-- again can get a fresh local game). The world seed is the same for every player and for the
-- whole run, so the last runs are remembered outside of any save (mod settings):
-- same seed as a run that didn't end = that run goes on.
local RUN_KEY = "noita_kirja_run_id"
local RUNS_SETTING = "noita_kirja_tracker.runs" -- "seed id ended;..." newest first
local run_logged = nil

local function world_seed()
  local ok, s = pcall(StatsGetValue, "world_seed")
  s = ok and tonumber(s) or nil
  if not s or s == 0 then
    local okm, m = pcall(MagicNumbersGetValue, "WORLD_SEED")
    s = okm and tonumber(m) or nil
  end
  if not s or s == 0 then return nil end
  return string.format("%.0f", s)
end

local function known_runs()
  local list = {}
  local ok, v = pcall(ModSettingGet, RUNS_SETTING)
  if ok and type(v) == "string" then
    for seed, id, ended in v:gmatch("([^ ;]+) ([^ ;]+) ([01])") do
      list[#list + 1] = { seed = seed, id = id, ended = ended == "1" }
    end
  end
  return list
end

local function remember_run(seed, id, ended)
  if not seed or not id then return end
  local parts = { seed .. " " .. id .. " " .. (ended and "1" or "0") }
  for _, r in ipairs(known_runs()) do
    if r.id ~= id and r.seed ~= seed and #parts < 6 then
      parts[#parts + 1] = r.seed .. " " .. r.id .. " " .. (r.ended and "1" or "0")
    end
  end
  pcall(ModSettingSet, RUNS_SETTING, table.concat(parts, ";"))
end

local function current_run()
  local ok, id = pcall(GlobalsGetValue, RUN_KEY, "")
  if not ok then return nil end
  if id and id ~= "" then
    if run_logged ~= id then
      log("continuing run: " .. id)
      run_logged = id
      remember_run(world_seed(), id, false)
    end
    return id
  end
  -- not in this game's save: a new game, or a run joined again
  local seed = world_seed()
  id = nil
  if seed then
    for _, r in ipairs(known_runs()) do
      if r.seed == seed and not r.ended then id = r.id; break end
    end
  end
  if id then
    log("same world as a run that didn't end (seed " .. seed .. "): continuing run " .. id)
  else
    id = string.format("%d-%d", os.time(), math.floor((os.clock() * 1000) % 1000000))
    log("new run: " .. id .. " (seed " .. tostring(seed) .. ")")
  end
  pcall(GlobalsSetValue, RUN_KEY, id)
  remember_run(seed, id, false)
  run_logged = id
  return id
end

-- The run ended (died / everybody down): nothing more is sent, so the end screen left
-- open doesn't count as time played. A new game starts the mod again.
local run_over = false

local function setup()
  tried = true
  local ok, c = pcall(dofile, DIR .. "config.lua")
  if not ok or type(c) ~= "table" or not c.key or c.key == "" or c.key:find("PASTE") then
    problem = "config.lua missing or without key: download the mod again from the Noita Kirja site."
    return
  end
  cfg = c
  if type(io) ~= "table" or not io.open then
    problem = "enable unsafe mods in the Mods menu."
    return
  end
  local okf, f = pcall(require, "ffi")
  if not okf or not f then
    problem = "enable unsafe mods in the Mods menu."
    return
  end
  ffi = f
  -- Absolute temp folder: works whatever folder Noita was started from
  local okt, tmp = pcall(os.getenv, "TEMP")
  if okt and tmp and tmp ~= "" then WORK = tmp .. "\\" end
  pcall(ffi.cdef, [[
    typedef struct {
      uint32_t cb; void* lpReserved; void* lpDesktop; void* lpTitle;
      uint32_t dwX; uint32_t dwY; uint32_t dwXSize; uint32_t dwYSize;
      uint32_t dwXCountChars; uint32_t dwYCountChars; uint32_t dwFillAttribute; uint32_t dwFlags;
      uint16_t wShowWindow; uint16_t cbReserved2; void* lpReserved2;
      void* hStdInput; void* hStdOutput; void* hStdError;
    } NKT_STARTUPINFOA;
    typedef struct { void* hProcess; void* hThread; uint32_t dwProcessId; uint32_t dwThreadId; } NKT_PROCESS_INFORMATION;
    int CreateProcessA(const char* app, char* cmd, void* pa, void* ta, int inherit, uint32_t flags,
                       void* env, const char* cwd, NKT_STARTUPINFOA* si, NKT_PROCESS_INFORMATION* pi);
    int CloseHandle(void* h);
  ]])
  local okc = pcall(function() CreateProcessA = ffi.C.CreateProcessA; CloseHandle = ffi.C.CloseHandle end)
  if not okc then problem = "could not access Windows (CreateProcessA)."; return end
  ready = true
end

-- Start a hidden process and return immediately.
local function run_hidden(cmd)
  local si = ffi.new("NKT_STARTUPINFOA")
  si.cb = ffi.sizeof(si)
  local pi = ffi.new("NKT_PROCESS_INFORMATION")
  local buf = ffi.new("char[?]", #cmd + 1, cmd)
  local CREATE_NO_WINDOW = 0x08000000
  if CreateProcessA(nil, buf, nil, nil, 0, CREATE_NO_WINDOW, nil, nil, si, pi) ~= 0 then
    CloseHandle(pi.hThread)
    CloseHandle(pi.hProcess)
    return true
  end
  return false
end

-- Put points that could not be delivered back in front of the queue.
local function requeue(pts)
  if not pts or #pts == 0 then return end
  local merged = {}
  for _, p in ipairs(pts) do merged[#merged + 1] = p end
  for _, p in ipairs(points) do merged[#merged + 1] = p end
  while #merged > MAX_POINTS do table.remove(merged, 1) end
  points = merged
end

-- Write the body to a file and let curl.exe post it in the background.
local function post(url, body, file, resp)
  local fh = io.open(file, "w")
  if not fh then
    if not reported.write then reported.write = true; say("cannot write " .. file .. ", retrying") end
    return false
  end
  fh:write(body)
  fh:close()
  pcall(os.remove, resp)
  local cmd = string.format(
    'curl.exe -s -m 8 -o "%s" -X POST "%s" -H "apikey: %s" -H "Content-Type: application/json" --data-binary "@%s"',
    resp, url, cfg.apikey, file)
  if run_hidden(cmd) then return true end
  if not reported.curl then reported.curl = true; say("could not start curl.exe (Windows 10/11 needed), retrying") end
  return false
end

local function run_json()
  local run = current_run()
  return (run and run:match("^[%w%-]+$")) and ('"' .. run .. '"') or "null"
end

-- ---------------------------------------------------------------------------
-- Run statistics: counters the game keeps itself for the current run (the numbers of
-- its end-of-run screen). Sent with the positions; the site only counts how much they grew.
-- ---------------------------------------------------------------------------
local STATS = {
  { "kills", "enemies_killed" },
  { "gold", "gold_all" },
  { "shots", "projectiles_shot" },
  { "kicks", "kicks" },
  { "damage", "damage_taken" },
}
local STATS_EVERY = 5      -- s: a counter changed while standing still = send after this long
local stats_off = false    -- the site doesn't take them yet (migration 013 not run)
local stats_token = nil    -- this game session (the site ignores late, older sends)
local stats_seq = 0
local stats_now = ""       -- last counters read, as JSON members
local stats_sent = ""      -- the ones of the last send
local stats_logged = false

local function read_stats()
  local parts = {}
  for _, s in ipairs(STATS) do
    local ok, v = pcall(StatsGetValue, s[2])
    v = ok and tonumber(v) or nil
    if v and v == v and v >= 0 and v < 1e12 then
      parts[#parts + 1] = '"' .. s[1] .. '":' .. (v == math.floor(v) and string.format("%d", v) or string.format("%.3f", v))
    end
  end
  stats_now = table.concat(parts, ",")
  if not stats_logged then
    stats_logged = true
    log("run stats: " .. (stats_now ~= "" and stats_now or "not available"))
  end
  return stats_now
end

local function send(pts)
  local parts = {}
  for i, p in ipairs(pts) do
    parts[i] = string.format("[%d,%d]", math.floor(p[1] + 0.5), math.floor(p[2] + 0.5))
  end
  local stats = stats_off and "" or read_stats()
  local stats_part = ""
  if stats ~= "" then
    if not stats_token then stats_token = string.format("%d-%d", os.time(), math.floor((os.clock() * 1000) % 1000000)) end
    stats_seq = stats_seq + 1
    stats_part = string.format(',"p_stats":{"t":"%s","n":%d,%s}', stats_token, stats_seq, stats)
  end
  local body = string.format('{"p_key":"%s","p_points":[%s],"p_radius":%d,"p_run":%s%s}',
    cfg.key, table.concat(parts, ","), tonumber(cfg.radius) or 200, run_json(), stats_part)

  -- Several slots so a slow answer never collides with the next send.
  local slot = nil
  for i = 1, SLOTS do if not slots[i] then slot = i; break end end
  if not slot then return false end -- all still busy: keep the points for later
  if post(cfg.url, body, WORK .. "noita_kirja_out" .. slot .. ".json", WORK .. "noita_kirja_response" .. slot .. ".txt") then
    slots[slot] = { at = now(), pts = pts }
    stats_sent = stats
    return true
  end
  return false
end

-- ---------------------------------------------------------------------------
-- Deaths: a small listener on your character (files/death.lua) notes what killed
-- you; the game's own "player died" event is a backup. Each death is sent once.
--
-- With Entangled Worlds a death is going down (heart statue...) until a friend
-- revives you: each one counts, the run only ends when everybody is down.
-- Entangled Worlds raises a run flag while YOUR character is down, and puts its own
-- damage listener on your character only (other players' copies look the same).
-- ---------------------------------------------------------------------------
local DEATH_SCRIPT = DIR .. "files/death.lua"
local DEATH_KEY = "noita_kirja_death"
local HIT_KEY = "noita_kirja_lasthit" -- last hit that said what it was (files/death.lua)
local EW_DAMAGE_SCRIPT = "mods/quant.ew/files/system/local_health/grab_damage_message.lua"
local EW_DOWN_FLAG = "ew_flag_notplayer_active"
local deaths = {}          -- waiting to be sent, oldest first: { body, tries, next_at, at }
local last_death = -1000   -- os.time() of the last death noted
local last_death_sent = -1000 -- the site takes one death per player every 15 s: the next one waits
local ew = false           -- Entangled Worlds is running (seen at start)
local ew_down = nil        -- your character is down (nil = not looked yet)
local ew_down_seen = -1000 -- os.time() your character was last seen down

local function json_str(s)
  if s == nil or s == "" then return "null" end
  local out = tostring(s):gsub('[%c"\\]', function(ch)
    if ch == '"' then return '\\"' elseif ch == "\\" then return "\\\\" end
    return " "
  end)
  return '"' .. out .. '"'
end

-- Name of a game text key ("$...") in the player's language.
local function tr(key)
  if not key or key == "" or key:sub(1, 1) ~= "$" then return key or "" end
  local ok, s = pcall(GameTextGetTranslatedOrNot, key)
  if ok and type(s) == "string" and s ~= "" then return s end
  return key
end

local function has_damage_script(e, script)
  for _, c in ipairs(EntityGetComponentIncludingDisabled(e, "LuaComponent") or {}) do
    if ComponentGetValue2(c, "script_damage_received") == script then return true end
  end
  return false
end

-- Make sure your character (not other players' copies) carries the listener.
local function watch_player()
  local seen = {}
  for _, tag in ipairs(ew and { "player_unit", "ew_peer", "polymorphed_player" } or { "player_unit" }) do
    for _, e in ipairs(EntityGetWithTag(tag) or {}) do
      if not seen[e] then
        seen[e] = true
        local mine
        if ew then
          mine = has_damage_script(e, EW_DAMAGE_SCRIPT) -- Entangled Worlds marks yours
        else
          mine = not EntityHasTag(e, "ew_peer") and not EntityHasTag(e, "ew_notplayer")
        end
        if mine and not has_damage_script(e, DEATH_SCRIPT) then
          EntityAddComponent2(e, "LuaComponent", { script_damage_received = DEATH_SCRIPT, execute_every_n_frame = -1 })
          log("death listener added to entity " .. e .. " (tags: " .. tostring(EntityGetTags(e)) .. ")")
        end
      end
    end
  end
end

-- source: which detector saw the death (written in the log)
-- distinct: surely a new death (Entangled Worlds: down again after a revive), even right after another
local function note_death(killer, damage, self_hit, x, y, source, distinct)
  local t = now()
  if not distinct and t - last_death < 10 then return end -- same death seen twice
  last_death = t
  killer, damage = killer or "", damage or ""
  if killer == "" and damage == "" then
    -- nothing said about the fatal hit: the last hit your character took, else the game's own "killed by"
    local okh, h = pcall(GlobalsGetValue, HIT_KEY, "")
    local hk, hd, hs, hf = (okh and type(h) == "string" and h or ""):match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
    local okk, kb = pcall(StatsGetValue, "killed_by")
    if hk then
      killer, damage, self_hit = hk, hd, hs == "1"
      local okf, f = pcall(GameGetFrameNum)
      local age = (okf and tonumber(hf)) and string.format("%.1f s before", (f - tonumber(hf)) / 60) or "?"
      source = source .. ", cause from the last hit (" .. age .. ")"
    elseif okk and type(kb) == "string" and kb ~= "" then
      damage = kb
      source = source .. ", cause from the game's 'killed by'"
    else
      source = source .. ", no cause known"
    end
  end
  pcall(GlobalsSetValue, HIT_KEY, "") -- the next life (multiplayer) starts clean
  local function num(v) v = tonumber(v); return v and string.format("%d", math.floor(v + 0.5)) or "null" end
  if #deaths >= 20 then table.remove(deaths, 1) end
  deaths[#deaths + 1] = {
    body = string.format(
      '{"p_key":"%s","p_run":%s,"p_killer":%s,"p_killer_name":%s,"p_damage":%s,"p_damage_name":%s,"p_self":%s,"p_x":%s,"p_y":%s}',
      cfg.key, run_json(), json_str(killer), json_str(tr(killer)), json_str(damage), json_str(tr(damage)),
      self_hit and "true" or "false", num(x), num(y)),
    tries = 0, next_at = 0, at = nil,
  }
  log("death noted by " .. source .. ": killer '" .. tostring(killer) .. "' (" .. tr(killer) .. "), damage '" .. tostring(damage) ..
    "' (" .. tr(damage) .. ")" .. (self_hit and ", by yourself" or "") .. " | run stats: " .. stats_now)
end

-- Pick up a death noted by the listener.
local function check_death()
  local ok, v = pcall(GlobalsGetValue, DEATH_KEY, "")
  if not ok or not v or v == "" then return end
  pcall(GlobalsSetValue, DEATH_KEY, "")
  local killer, damage, self_hit, x, y = v:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
  if not killer then return end
  if ew then
    -- with Entangled Worlds a "fatal" hit doesn't end anything by itself (and the run's end
    -- deals one to everybody): the death is counted when your character goes down
    log("fatal hit seen: killer '" .. killer .. "', damage '" .. damage .. "'")
  else
    note_death(killer, damage, self_hit == "1", x, y, "the listener")
  end
end

-- Entangled Worlds: your character going down is a death (its cause: the last hit taken).
local function check_ew_down()
  if not ew then return end
  local ok, v = pcall(GameHasFlagRun, EW_DOWN_FLAG)
  if not ok then return end
  v = (v == true)
  if v then ew_down_seen = now() end
  if ew_down == nil then
    if v then log("Entangled Worlds: you are down (game started or continued that way)") end
  elseif v and not ew_down then
    local okc, x, y = pcall(GameGetCameraPos)
    note_death("", "", false, okc and x or nil, okc and y or nil, "Entangled Worlds (you went down)", true)
  elseif not v and ew_down then
    log("Entangled Worlds: you are back up (revived, or the run ended)")
  end
  ew_down = v
end

-- Send the deaths waiting, one at a time (retried a few times, never blocks the positions).
local function pump_death()
  local death = deaths[1]
  if not death then return end
  local t = now()
  local file, resp = WORK .. "noita_kirja_out_death.json", WORK .. "noita_kirja_response_death.txt"
  local function failed()
    death.at = nil
    death.tries = death.tries + 1
    death.next_at = t + 10
    if death.tries >= 5 then log("death not sent, given up"); table.remove(deaths, 1) end
  end
  if death.at then
    local txt = ""
    local f = io.open(resp, "r")
    if f then txt = f:read("*a") or ""; f:close() end
    local n = txt:match("^%s*(%d+)%s*$")
    if n then
      log(n == "0" and "death already counted by the site" or "death sent")
      table.remove(deaths, 1)
      last_death_sent = t
    elseif (txt ~= "" and txt:find("}")) or t - death.at > ANSWER_TIMEOUT then
      if txt ~= "" then log("death not sent: " .. txt:sub(1, 160)) end
      failed()
    end
    return
  end
  if t < death.next_at or t < last_death_sent + 16 then return end
  local url = cfg.url:gsub("/rpc/track$", "/rpc/track_death")
  if post(url, death.body, file, resp) then death.at = t else failed() end
end

local ok_count, fail_count = 0, 0

local function mark_ok()
  last_ok = now()
  if not connected then
    connected = true
    if ever_connected then say("connection back, tracking again") else say("connected, your map is being revealed") end
    ever_connected = true
  end
end

-- Read the server answers of previous sends.
local function check_responses()
  local t = now()
  for slot = 1, SLOTS do
    local s = slots[slot]
    if s then
      local txt = ""
      local f = io.open(WORK .. "noita_kirja_response" .. slot .. ".txt", "r")
      if f then txt = f:read("*a") or ""; f:close() end
      if txt:match("^%s*%d+%s*$") then
        slots[slot] = nil
        mark_ok()
        ok_count = ok_count + 1
      elseif txt ~= "" and txt:find("}") then
        slots[slot] = nil
        requeue(s.pts)
        if txt:find("p_stats", 1, true) then
          -- the site is older than this mod: keep tracking the map without the run statistics
          if not stats_off then stats_off = true; log("the site does not take run stats yet: positions only") end
        else
          local msg = txt:match('"message"%s*:%s*"([^"]*)"') or txt:sub(1, 120)
          if not reported[msg] then reported[msg] = true; say("server error: " .. msg) end
        end
      elseif t - s.at > ANSWER_TIMEOUT then
        slots[slot] = nil -- no answer (no internet, site asleep...): try again later
        requeue(s.pts)
        fail_count = fail_count + 1
      end
    end
  end
  if connected and last_ok and t - last_ok > LOST_AFTER then
    connected = false
    say("connection lost, retrying automatically...")
  end
end

-- Where the player really is.
-- The camera always follows what you control (or watch), so it is the reference.
-- Entities tagged as players are only trusted when they are near the camera:
-- Entangled Worlds can leave player-like entities behind (other players = "ew_peer",
-- dead / polymorphed copies = "ew_notplayer"...) that do not move with you.
local NEAR_CAMERA = 500     -- world px
local last_source = nil
local last_detail_log = 0

local function current_position()
  local okc, cx, cy = pcall(GameGetCameraPos)
  if not okc then cx, cy = nil, nil end
  local best, bx, by, bd = nil, nil, nil, math.huge
  local seen = {}
  for _, tag in ipairs({ "player_unit", "polymorphed_player" }) do
    for _, e in ipairs(EntityGetWithTag(tag) or {}) do
      if not seen[e] and not EntityHasTag(e, "ew_peer") then
        seen[e] = true
        local x, y = EntityGetTransform(e)
        if x and y then
          local d = cx and math.sqrt((x - cx) ^ 2 + (y - cy) ^ 2) or 0
          if not EntityHasTag(e, "ew_notplayer") then d = d - 1 end -- prefer the real player on ties
          if d < bd then best, bx, by, bd = e, x, y, d end
        end
      end
    end
  end

  local source, x, y
  if best and (not cx or bd <= NEAR_CAMERA) then
    source, x, y = "entity " .. best, bx, by
  elseif cx then
    source, x, y = "camera", cx, cy
  else
    return nil
  end

  -- Log when the source changes, plus one line per minute.
  local t = os.time()
  if source ~= last_source or t - last_detail_log >= 60 then
    local extra = ""
    if best then
      extra = string.format(" | nearest player entity %d at %.0f px (tags: %s)", best, math.max(0, bd), tostring(EntityGetTags(best)))
    else
      extra = " | no player entity found"
    end
    log(string.format("position from %s: %.0f, %.0f%s | sends ok %d, failed %d, queued points %d | run stats: %s",
      source, x, y, extra, ok_count, fail_count, #points, stats_off and "off" or stats_now))
    last_source = source
    last_detail_log = t
  end
  return x, y
end

local function start()
  setup()
  local okm, on = pcall(ModIsEnabled, "quant.ew")
  ew = okm and on == true
  if ready then say("tracker active"); log("Entangled Worlds: " .. (ew and "yes" or "no")) else GamePrint("Noita Kirja tracker: " .. (problem or "not ready")) end
end

function OnPlayerSpawned(player)
  if not tried then start() end
end

-- The game's own death event (backup for the listener).
function OnPlayerDied(player)
  if not ready then return end
  local ok, err = pcall(function()
    check_death()
    check_ew_down()
    if ew and now() - ew_down_seen <= 15 then
      -- Entangled Worlds ends the run once everybody is down: your death was counted then
      log("game over (your death was already counted when you went down)")
    elseif now() - last_death >= 10 then
      -- the listener saw nothing: note_death finds the cause (the last hit, else "killed by")
      local x, y = EntityGetTransform(player)
      note_death("", "", false, x, y, "the game's death event")
    end
    pump_death()
  end)
  if not ok and not reported.died then reported.died = true; log("death event error: " .. tostring(err)) end
  -- the end of the run: last positions and counters, then nothing more (time stops here)
  if not run_over then
    local okr, errr = pcall(function()
      if #points > 0 then
        local batch = points
        points = {}
        send(batch)
      end
      remember_run(world_seed(), current_run(), true)
    end)
    run_over = true
    log("run over: tracking stopped (time stops counting)" .. (okr and "" or (" | " .. tostring(errr))))
  end
end

function OnWorldPostUpdate()
  local frame = GameGetFrameNum()
  if frame % SAMPLE_FRAMES ~= 0 then return end
  if not tried and frame > 60 then start() end -- some multiplayer mods skip OnPlayerSpawned
  if not ready then return end
  -- deaths: kept apart so a problem there never stops the map
  local okd, errd = pcall(function()
    watch_player()
    check_death()
    check_ew_down()
    pump_death()
  end)
  if not okd and not reported.death then reported.death = true; log("death tracking error: " .. tostring(errd)) end
  local ok, err = pcall(function()
    check_responses()
    if run_over then return end
    local x, y = current_position()
    if not x or not y then return end

    if not last_x or (x - last_x) ^ 2 + (y - last_y) ^ 2 >= MIN_MOVE * MIN_MOVE then
      points[#points + 1] = { x, y }
      last_x, last_y = x, y
      if #points > MAX_POINTS then table.remove(points, 1) end
    end

    local t = now()
    if t < last_send then last_send = t end -- clock went back: do not wait forever
    if t < retry_at then return end
    local since = t - last_send
    local stats_changed = not stats_off and read_stats() ~= stats_sent
    if (#points > 0 and since >= SEND_SECONDS) or (stats_changed and since >= STATS_EVERY) or since >= HEARTBEAT_SECONDS then
      if #points == 0 then points[1] = { x, y } end
      -- the server accepts at most 200 points per call: send the oldest 150, keep the rest
      local batch, rest = {}, {}
      for i, p in ipairs(points) do
        if i <= 150 then batch[#batch + 1] = p else rest[#rest + 1] = p end
      end
      points = rest
      last_send = t
      if not send(batch) then
        requeue(batch)
        retry_at = t + 5
      end
    end
  end)
  if not ok then
    -- Never stop for good: note it and try again a bit later.
    retry_at = now() + 5
    if not reported.lua then reported.lua = true; say("tracker error (will retry): " .. tostring(err)) end
  end
end
