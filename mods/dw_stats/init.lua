-- dw_stats — volitelné hlášení ven: výsledky CTF a stav serveru do
-- Supabase (žebříčky, web „kdo hraje“) a krátké zprávy na Discord.
--
-- Bez nastavení nedělá nic. Server (ne hra u hráče) potřebuje v SVÉM
-- minetest.conf / server.conf:
--     secure.http_mods = dw_stats
--     dw_stats_url = https://<projekt>.supabase.co
--     dw_stats_key = <anon key>
--     dw_stats_secret = <tajemství z tools/supabase/schema.sql>
--     dw_discord_webhook = https://discord.com/api/webhooks/...
-- host.sh to umí zapsat z proměnných STATS_URL, STATS_KEY, STATS_SECRET,
-- DISCORD_WEBHOOK. Do Supabase se zapisuje jen přes funkce, které ověřují
-- tajemství — samotný anon klíč (je veřejný) zápis nedovolí.

local http = core.request_http_api and core.request_http_api()
local set = core.settings
local URL = set:get("dw_stats_url") or ""
local KEY = set:get("dw_stats_key") or ""
local SECRET = set:get("dw_stats_secret") or ""
local HOOK = set:get("dw_discord_webhook") or ""
local SERVER = set:get("server_name") or "DoggioWars"

local supa = http and URL ~= "" and KEY ~= "" and SECRET ~= ""
local discord = http and HOOK ~= ""

if not http then
    if URL ~= "" or HOOK ~= "" then
        core.log("warning", "[dw_stats] configured but HTTP is not allowed — add "
            .. "'secure.http_mods = dw_stats' to the server's minetest.conf")
    end
    return
end
if not supa and not discord then return end
core.log("action", "[dw_stats] Supabase: " .. tostring(supa) .. ", Discord: " .. tostring(discord))

local function post(url, headers, body, what)
    http.fetch({
        url = url, method = "POST", timeout = 10,
        extra_headers = headers, data = core.write_json(body),
    }, function(res)
        if not res.succeeded or (res.code or 0) >= 300 then
            core.log("warning", ("[dw_stats] %s failed: HTTP %s %s"):format(
                what, tostring(res.code), (res.data or ""):sub(1, 200)))
        end
    end)
end

local function rpc(fn, args)
    if not supa then return end
    args.secret = SECRET
    post(URL .. "/rest/v1/rpc/" .. fn, {
        "apikey: " .. KEY, "Authorization: Bearer " .. KEY,
        "Content-Type: application/json",
    }, args, fn)
end

local last_discord = -1e9
local function say(text, force)
    if not discord then return end
    local t = core.get_us_time() / 1e6
    -- nejvýš jedna „pozvánka“ za 10 min; výsledky zápasů vždy
    if not force and t - last_discord < 600 then return end
    last_discord = t
    post(HOOK, {"Content-Type: application/json"},
        {content = text, username = "DoggioWars"}, "discord")
end

---------------------------------------------------------------------------
-- Stav serveru: kdo je online (web, Discord pozvánka)
---------------------------------------------------------------------------

local MIN_PLAYERS = tonumber(set:get("dw_ctf_min_players")) or 4

local function names()
    local out = {}
    for _, p in ipairs(core.get_connected_players()) do
        out[#out + 1] = p:get_player_name()
    end
    return out
end

local function report()
    local list = names()
    rpc("report_status", {p_server = SERVER, p_online = #list, p_players = list})
    return #list
end

core.register_on_joinplayer(function()
    core.after(1, function()
        local n = report()
        if n == 1 then
            say(("✈️ Someone is flying on **%s** — join in!"):format(SERVER))
        elseif n == MIN_PLAYERS then
            say(("✈️ %d pilots on **%s** — enough for Capture the Flag!"):format(n, SERVER))
        end
    end)
end)
core.register_on_leaveplayer(function()
    core.after(1, report)
end)

local acc = 0
core.register_globalstep(function(dtime)
    acc = acc + dtime
    if acc < 60 then return end
    acc = 0
    report()
end)
core.register_on_shutdown(function()
    rpc("report_status", {p_server = SERVER, p_online = 0, p_players = {}})
end)

---------------------------------------------------------------------------
-- Výsledky CTF
---------------------------------------------------------------------------

local ctf = doggiowars.ctf
if not ctf then return end

table.insert(ctf.start_hooks, function()
    say(("🚩 Capture the Flag started on **%s** with %d pilots."):format(
        SERVER, #core.get_connected_players()), true)
end)

table.insert(ctf.end_hooks, function(res)
    rpc("submit_match", {p_server = SERVER, p_match = res})
    local lines = {("🏁 **%s** — %s  (red %d : %d blue)"):format(SERVER,
        res.winner and (res.winner:upper() .. " wins") or "draw",
        res.caps.red, res.caps.blue)}
    for i = 1, math.min(3, #res.players) do
        local r = res.players[i]
        lines[#lines + 1] = ("%d. %s (%s) — %d pts, %d kills, %d flags"):format(
            i, r.name, r.team or "?", r.points, r.kills, r.caps)
    end
    say(table.concat(lines, "\n"), true)
end)
