-- dw_core/teams.lua
-- Týmy pro hru více hráčů: červení a modří. Každý hráč je po připojení
-- v jednom z nich (do menšího), spoluhráči se navzájem nezraní, vidí se
-- přes HUD značky (jméno + vzdálenost i skrz ostrov) a na mapě.
--
-- Rychlé hlášky (/q) jdou jen týmu a každému se ukážou v JEHO jazyce —
-- na gamepadu a dotyku se psát nedá, proto i formulář s tlačítky.
--
-- Pro jednoho hráče se nic nemění: je sám v týmu, nikoho netrefí.

local S = minetest.get_translator("dw_core")
local hud = doggiowars.hud

local teams = {}
doggiowars.teams = teams

teams.DEF = {
    red  = {label = S("RED"),  color = "#ff5a4e", num = 0xFF5A4E,
            tint = "#ff3b30"},
    blue = {label = S("BLUE"), color = "#4ea8ff", num = 0x4EA8FF,
            tint = "#2f7dff"},
}
teams.ORDER = {"red", "blue"}

local member = {}       -- jméno → "red" | "blue"
teams.member = member

-- Palba do vlastních: "off" (výchozí) | "on". Server může přepnout
-- v minetest.conf (dw_friendly_fire = on).
local FRIENDLY_FIRE = minetest.settings:get("dw_friendly_fire") == "on"

function teams.of(name)
    return name and member[name]
end

function teams.count(team)
    local n = 0
    for _, t in pairs(member) do
        if t == team then n = n + 1 end
    end
    return n
end

function teams.players(team)
    local out = {}
    for name, t in pairs(member) do
        if t == team then
            local p = minetest.get_player_by_name(name)
            if p then out[#out + 1] = p end
        end
    end
    return out
end

function teams.other(team)
    return team == "red" and "blue" or "red"
end

function teams.colorize(team, text)
    local d = teams.DEF[team]
    return d and minetest.colorize(d.color, text) or text
end

-- Barva trupu a jmenovky podle týmu
local function paint(player)
    local name = player:get_player_name()
    local t = member[name]
    local d = t and teams.DEF[t]
    if not d then return end
    player:set_nametag_attributes({
        color = d.color,
        bgcolor = "#00000080",
        text = name,
    })
    local f = doggiowars.get_player_fighter(player)
    if f then
        f.object:set_properties({textures = {
            "doggiowars_fighter_01.png^[multiply:" .. d.tint,
        }})
    end
end

-- Hooky pro ctf.lua: fn(name, new_team, old_team)
teams.change_hooks = {}

function teams.set(name, team, quiet)
    local old = member[name]
    if old == team then return end
    member[name] = team
    local p = minetest.get_player_by_name(name)
    if p then paint(p) end
    for _, fn in ipairs(teams.change_hooks) do fn(name, team, old) end
    if not quiet then
        minetest.chat_send_all(S("@1 joined team @2.", name,
            teams.colorize(team, teams.DEF[team].label)))
    end
end

-- Do menšího týmu; při shodě náhodně
function teams.auto_pick()
    local r, b = teams.count("red"), teams.count("blue")
    if r < b then return "red" end
    if b < r then return "blue" end
    return teams.ORDER[math.random(1, 2)]
end

-- Rozdělit všechny připojené znovu napůl (začátek CTF zápasu)
function teams.shuffle()
    local names = {}
    for _, p in ipairs(minetest.get_connected_players()) do
        names[#names + 1] = p:get_player_name()
    end
    for i = #names, 2, -1 do          -- Fisher–Yates
        local j = math.random(1, i)
        names[i], names[j] = names[j], names[i]
    end
    for i, name in ipairs(names) do
        teams.set(name, i % 2 == 1 and "red" or "blue", true)
    end
end

-- Volá weapons.lua: smí střelec zranit oběť?
function doggiowars.can_damage(shooter, victim)
    if FRIENDLY_FIRE or not shooter or not victim then return true end
    local a, b = member[shooter], member[victim]
    return not (a and a == b)
end

table.insert(doggiowars.mount_hooks, function(player)
    paint(player)
end)

---------------------------------------------------------------------------
-- Připojení / odchod: tým, kdo je online a kde
---------------------------------------------------------------------------

local function where(name)
    local p = minetest.get_player_by_name(name)
    if not p then return "?" end
    local pos = p:get_pos()
    local isl, d = doggiowars.nearest_island(pos.x, pos.z)
    if isl and isl.biome and d and d < isl.radius + 300 then
        return isl.biome.name
    end
    return S("open sky")
end

local function who_lines()
    local lines = {}
    for _, p in ipairs(minetest.get_connected_players()) do
        local name = p:get_player_name()
        local t = member[name]
        lines[#lines + 1] = "  " .. teams.colorize(t, name) .. " — " .. where(name)
    end
    return lines
end

minetest.register_on_joinplayer(function(player)
    local name = player:get_player_name()
    teams.set(name, teams.auto_pick(), true)
    local t = member[name]
    minetest.chat_send_player(name, S("You are on team @1.",
        teams.colorize(t, teams.DEF[t].label)))
    local n = #minetest.get_connected_players()
    if n > 1 then
        minetest.chat_send_player(name, S("@1 pilots online:", n) .. "\n"
            .. table.concat(who_lines(), "\n") .. "\n"
            .. S("Fly to a teammate: /fly <name>. Quick messages: /q"))
        for _, p in ipairs(minetest.get_connected_players()) do
            local other = p:get_player_name()
            if other ~= name then
                minetest.chat_send_player(other, S("@1 is here (team @2).",
                    name, teams.colorize(t, teams.DEF[t].label)))
            end
        end
    end
end)

minetest.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    local old = member[name]
    member[name] = nil
    for _, fn in ipairs(teams.change_hooks) do fn(name, nil, old) end
end)

minetest.register_chatcommand("who", {
    description = S("Who is online, on which team and where"),
    func = function()
        return true, table.concat(who_lines(), "\n")
    end,
})

minetest.register_chatcommand("team", {
    description = S("Show or switch your team"),
    params = "[red|blue]",
    func = function(name, param)
        param = (param or ""):lower():gsub("%s+", "")
        local cur = member[name]
        if param == "" then
            return true, S("You are on team @1.",
                teams.colorize(cur, cur and teams.DEF[cur].label or "?"))
        end
        if not teams.DEF[param] then
            return false, S("Teams: red, blue")
        end
        if param == cur then return true end
        if teams.locked and teams.locked() then
            return false, S("Teams are locked during a match.")
        end
        -- nedovolit přetížit tým o víc než jednoho hráče
        if teams.count(param) > teams.count(cur) then
            return false, S("Team @1 already has more pilots.",
                teams.DEF[param].label)
        end
        teams.set(name, param)
        return true
    end,
})

---------------------------------------------------------------------------
-- Přelet ke spoluhráči — nejrychlejší cesta, jak se ve velkém světě potkat
---------------------------------------------------------------------------

local FLY_COOLDOWN = 30
local last_fly = {}

minetest.register_chatcommand("fly", {
    description = S("Fly to a teammate (every @1 s)", FLY_COOLDOWN),
    params = "<name>",
    privs = {interact = true},
    func = function(name, param)
        local target = (param or ""):gsub("%s+", "")
        local me = minetest.get_player_by_name(name)
        local tp = minetest.get_player_by_name(target)
        if not me or not tp or target == name then
            return false, S("Pilot @1 is not online.", target)
        end
        if member[target] ~= member[name] then
            return false, S("@1 is not on your team.", target)
        end
        if doggiowars.ctf and doggiowars.ctf.running() then
            return false, S("Not during a match.")
        end
        local now = minetest.get_us_time() / 1e6
        if last_fly[name] and now - last_fly[name] < FLY_COOLDOWN then
            return false, S("Wait @1 s.", math.ceil(FLY_COOLDOWN - (now - last_fly[name])))
        end
        last_fly[name] = now
        local tf = doggiowars.get_player_fighter(tp)
        local pos = (tf and tf.object:get_pos()) or tp:get_pos()
        -- kousek za spoluhráčem a nad ním, pohledem stejným směrem
        local yaw = tp:get_look_horizontal() or 0
        local back = minetest.yaw_to_dir(yaw)
        local sp = {x = pos.x - back.x * 25, y = pos.y + 8, z = pos.z - back.z * 25}
        doggiowars.fly_player_to(me, sp, yaw)
        minetest.chat_send_player(target, S("@1 is flying to you.", name))
        return true
    end,
})

---------------------------------------------------------------------------
-- Značky spoluhráčů na HUD (waypoint: jméno + vzdálenost, i přes ostrov)
---------------------------------------------------------------------------

local marks = {}     -- viewer → {target → true}
local MARK_RANGE = 2000

local function update_marks(viewer)
    local vname = viewer:get_player_name()
    local t = member[vname]
    local mine = marks[vname] or {}
    marks[vname] = mine
    local seen = {}
    for _, p in ipairs(t and teams.players(t) or {}) do
        local tname = p:get_player_name()
        if tname ~= vname then
            local f = doggiowars.get_player_fighter(p)
            local pos = f and f.object:get_pos()
            local vpos = viewer:get_pos()
            if pos and vpos and vector.distance(pos, vpos) < MARK_RANGE then
                seen[tname] = true
                local key = "mate_" .. tname
                if mine[tname] then
                    hud.set(viewer, key, {world_pos = pos})
                else
                    hud.add(viewer, key, {
                        type = "waypoint",
                        name = tname,
                        text = " m",
                        precision = 1,
                        number = teams.DEF[t].num,
                        world_pos = pos,
                        z_index = 40,
                    })
                    mine[tname] = true
                end
            end
        end
    end
    for tname in pairs(mine) do
        if not seen[tname] then
            hud.remove_key(viewer, "mate_" .. tname)
            mine[tname] = nil
        end
    end
end

local acc = 0
minetest.register_globalstep(function(dtime)
    acc = acc + dtime
    if acc < 0.3 then return end
    acc = 0
    for _, p in ipairs(minetest.get_connected_players()) do
        update_marks(p)
    end
end)

minetest.register_on_leaveplayer(function(player)
    marks[player:get_player_name()] = nil
end)

-- Pro map.lua: spoluhráči jako barevné tečky
local function map_dots(viewer)
    local out = {}
    local t = member[viewer:get_player_name()]
    if not t then return out end
    for _, p in ipairs(teams.players(t)) do
        if p ~= viewer then
            local f = doggiowars.get_player_fighter(p)
            local pos = f and f.object:get_pos()
            if pos then
                out[#out + 1] = {pos = pos, color = teams.DEF[t].color, size = 9}
            end
        end
    end
    return out
end
table.insert(doggiowars.map_dot_sources, map_dots)

---------------------------------------------------------------------------
-- Rychlé hlášky — /q <číslo> nebo /q bez čísla = tlačítka
---------------------------------------------------------------------------

local QUICK = {
    S("Help!"),
    S("Attack!"),
    S("Defend the flag!"),
    S("On my way!"),
    S("Enemy flag carrier!"),
    S("Build here!"),
    S("Thanks!"),
    S("Good game!"),
}
teams.QUICK = QUICK

function teams.say(name, idx)
    local msg = QUICK[idx]
    if not msg then return false end
    local t = member[name]
    local line = teams.colorize(t, "[" .. name .. "]") .. " " .. msg
    for _, p in ipairs(t and teams.players(t) or minetest.get_connected_players()) do
        minetest.chat_send_player(p:get_player_name(), line)
    end
    -- autor + zpráva i jako flash spoluhráčům poblíž (není nutné číst chat)
    local me = minetest.get_player_by_name(name)
    local mpos = me and me:get_pos()
    for _, p in ipairs(t and teams.players(t) or {}) do
        if p ~= me and mpos and vector.distance(p:get_pos(), mpos) < 400 then
            hud.flash(p, name .. ": " .. msg, teams.DEF[t].num)
        end
    end
    return true
end

local function quick_formspec()
    local fs = {"formspec_version[4]size[8,7.4]",
        "label[0.4,0.5;" .. minetest.formspec_escape(S("Quick message to your team")) .. "]"}
    for i, msg in ipairs(QUICK) do
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        fs[#fs + 1] = string.format("button_exit[%.1f,%.1f;3.5,1.2;q%d;%s]",
            0.4 + col * 3.8, 1.0 + row * 1.5, i, minetest.formspec_escape(msg))
    end
    return table.concat(fs)
end

minetest.register_on_player_receive_fields(function(player, formname, fields)
    if formname ~= "doggiowars:quick" then return end
    for i = 1, #QUICK do
        if fields["q" .. i] then
            teams.say(player:get_player_name(), i)
            return true
        end
    end
    return true
end)

minetest.register_chatcommand("q", {
    description = S("Quick message to your team (/q 1-8, or /q for buttons)"),
    params = "[1-8]",
    func = function(name, param)
        local idx = tonumber(param)
        if idx then
            if teams.say(name, idx) then return true end
            return false, S("Quick messages: 1-@1", #QUICK)
        end
        minetest.show_formspec(name, "doggiowars:quick", quick_formspec())
        return true
    end,
})
