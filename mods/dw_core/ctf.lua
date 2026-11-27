-- dw_core/ctf.lua
-- Capture The Flag: červení proti modrým, každý tým má ponorky i stíhačky.
--
-- Aréna = dva ostrovy ~900 m od sebe. Vlajka leží v TREZORU uvnitř
-- ostrova (dutina ~20 m pod povrchem) — útočník se k ní musí prostřílet
-- tunelem. Ukořistěnou vlajku je potřeba donést na VLASTNÍ PLOŠINU
-- (zářící bod nad vlastním ostrovem), a to jen když vlastní vlajka leží
-- doma. Ponorka, která vlajku vynese z tunelu, ji předá stíhačce prostým
-- přiblížením — stíhačka ji doveze rychleji.
--
-- Každý zápas se hraje na DALŠÍ dvojici ostrovů (aréna se posouvá
-- světem), takže tunely z minulého zápasu nevadí a nic se nemusí
-- přegenerovávat.
--
-- Pravidla: 15 min, kdo první 3 vlajky; jinak víc vlajek, při shodě víc
-- týmových bodů. Prvních 60 s je stavění (vlajky nejdou vzít). Respawn
-- ve vlnách po 8 s na vlastní základně, 3 s ochrana po spawnu.

local S = minetest.get_translator("dw_core")
local hud = doggiowars.hud
local teams = doggiowars.teams
local fortify = doggiowars.fortify

local ctf = {}
doggiowars.ctf = ctf

local MATCH_TIME     = 15 * 60
local BUILD_TIME     = 60
local CAPS_TO_WIN    = 3
local END_PAUSE      = 15
local WAVE           = 8
local SPAWN_PROTECT  = 3
local PICK_R         = 5
local CAP_R          = 18
local HANDOVER_R     = 7
local DROP_RETURN    = 30
local CARRIER_SPEED  = 30      -- stíhačka s vlajkou (max 40)
local MODE_SWITCH_R  = 90      -- přepnout režim jen u vlastní základny
local NO_BUILD_FLAG_R = 6
local ARENA_PAD      = 500     -- m za ostrovy, kam se ještě smí
local OUT_GRACE      = 5
local VAULT_DEPTH    = 18
local MIN_ISL_DIST   = 650
local MAX_ISL_DIST   = 1300

local POINTS = {
    capture = 50, capture_assist = 20, pickup = 10, ret = 15,
    kill = 10, kill_carrier = 25, kill_defend = 15, shield = 20,
    absorb = 1, absorb_cap = 30,
}

local storage = minetest.get_mod_storage()
local st = nil        -- běžící zápas, nil = žádný
ctf.POINTS = POINTS

function ctf.running()
    return st ~= nil
end

local function now()
    return minetest.get_us_time() / 1e6
end

local function team_label(t)
    return teams.colorize(t, teams.DEF[t].label)
end

local function pdata(name)
    if not st then return nil end
    local d = st.players[name]
    if not d then
        d = {team = teams.of(name), points = 0, kills = 0, deaths = 0,
             caps = 0, returns = 0, absorb = 0}
        st.players[name] = d
    end
    d.team = teams.of(name) or d.team
    return d
end

local function award(name, pts, why)
    local d = name and pdata(name)
    if not d then return end
    d.points = d.points + pts
    local p = minetest.get_player_by_name(name)
    if p and why then
        hud.flash(p, "+" .. pts .. "  " .. why, 0xFFD75E)
    end
end

---------------------------------------------------------------------------
-- Aréna: výběr dvojice ostrovů
---------------------------------------------------------------------------

local function good_island(isl)
    return isl and isl.radius >= 80 and isl.shape ~= "spire"
end

-- Ostrovy kolem buňky (bx, 0); další zápas = posun o 12 buněk (~4 km)
local function pick_arena(index)
    local grid = doggiowars.ISLAND_GRID
    local seed = doggiowars.get_world_seed()
    local bx = index * 12
    local a
    for r = 0, 3 do
        for dx = -r, r do
            for dz = -r, r do
                local isl = doggiowars.island_for_cell(bx + dx, dz, seed)
                if not a and good_island(isl) then a = isl end
            end
        end
        if a then break end
    end
    if not a then return nil end
    local best, bestd
    local acx, acz = math.floor(a.x / grid), math.floor(a.z / grid)
    for dx = -5, 5 do
        for dz = -5, 5 do
            local isl = doggiowars.island_for_cell(acx + dx, acz + dz, seed)
            if good_island(isl) and isl ~= a then
                local d = math.sqrt((isl.x - a.x) ^ 2 + (isl.z - a.z) ^ 2)
                if d >= MIN_ISL_DIST and d <= MAX_ISL_DIST
                        and (not bestd or math.abs(d - 900) < math.abs(bestd - 900)) then
                    best, bestd = isl, d
                end
            end
        end
    end
    if not best then return nil end
    return a, best, bestd
end

---------------------------------------------------------------------------
-- Vlajka (entita)
---------------------------------------------------------------------------

minetest.register_entity(":doggiowars:flag", {
    initial_properties = {
        visual = "cube",
        visual_size = {x = 1.4, y = 2.2},
        textures = {"doggiowars_map_dot.png"},
        physical = false,
        pointable = false,
        glow = 14,
        static_save = false,
        automatic_rotate = 1.5,
    },
    on_step = function(self)
        -- osiřelá vlajka (zápas skončil / byla vzata) zmizí
        local f = st and st.flags[self._team or ""]
        if not f or f.obj ~= self.object then self.object:remove() end
    end,
})

local function flag_tex(team)
    local c = teams.DEF[team].color
    local t = "doggiowars_crystal.png^[colorize:" .. c .. ":200"
    return {t, t, t, t, t, t}
end

local function remove_flag_obj(f)
    if f.obj and f.obj:get_pos() then f.obj:remove() end
    f.obj = nil
end

local function ensure_flag_obj(team)
    local f = st.flags[team]
    if f.state == "carried" then
        remove_flag_obj(f)
        return
    end
    if f.obj and f.obj:get_pos() then return end
    -- jen když je někdo blízko (jinak by se entita v neaktivním bloku
    -- hned zase zahodila)
    local near = false
    for _, p in ipairs(minetest.get_connected_players()) do
        if vector.distance(p:get_pos(), f.pos) < 300 then near = true break end
    end
    if not near then return end
    local obj = minetest.add_entity(f.pos, "doggiowars:flag")
    local ent = obj and obj:get_luaentity()
    if not ent then return end
    ent._team = team
    obj:set_properties({textures = flag_tex(team),
        nametag = S("FLAG"), nametag_color = teams.DEF[team].color})
    f.obj = obj
end

---------------------------------------------------------------------------
-- Příprava základen (trezor se vyhloubí, až je střed ostrova vygenerovaný)
---------------------------------------------------------------------------

local function base_spawn(base)
    return base.spawn, base.yaw
end

local function carve_vault(pos)
    local vm = minetest.get_voxel_manip()
    local e1, e2 = vm:read_from_map(vector.subtract(pos, 4), vector.add(pos, 4))
    local area = VoxelArea:new({MinEdge = e1, MaxEdge = e2})
    local data = vm:get_data()
    local air = minetest.CONTENT_AIR
    local light = doggiowars.HEADLIGHT_NODE
        and minetest.get_content_id(doggiowars.HEADLIGHT_NODE)
    for z = -3, 3 do for y = -3, 3 do for x = -3, 3 do
        if x * x + y * y + z * z <= 10 then
            data[area:index(pos.x + x, pos.y + y, pos.z + z)] = air
        end
    end end end
    if light then data[area:index(pos.x, pos.y + 2, pos.z)] = light end
    vm:set_data(data)
    vm:write_to_map(true)
end

local function prepare_base(team, isl, other, on_ready)
    -- spawn na straně odvrácené od soupeře, pohledem k vlastnímu ostrovu
    local away_x = isl.x + (isl.x - other.x)
    local away_z = isl.z + (isl.z - other.z)
    local spawn, yaw = doggiowars.island_approach(isl, away_x, away_z)
    local base = {isl = isl, spawn = spawn, yaw = yaw}
    st.bases[team] = base

    local minp = {x = isl.x - 10, y = isl.y - isl.radius, z = isl.z - 10}
    local maxp = {x = isl.x + 10, y = math.floor(isl.y + isl.radius * 2.7 + 40), z = isl.z + 10}
    local token = st.token
    minetest.emerge_area(minp, maxp, function(_, _, remaining)
        if remaining > 0 or not st or st.token ~= token then return end
        local surf = doggiowars.island_surface_y(isl, isl.x, isl.z)
            or math.floor(isl.y + isl.radius * 0.55)
        base.pad = {x = isl.x, y = surf + 25, z = isl.z}
        local vault = {x = isl.x, y = surf - VAULT_DEPTH, z = isl.z}
        carve_vault(vault)
        base.home = vault
        st.flags[team] = {state = "home", pos = vector.copy(vault)}
        on_ready()
    end)
end

---------------------------------------------------------------------------
-- HUD zápasu
---------------------------------------------------------------------------

local hud_on = {}

local function clock(sec)
    sec = math.max(0, math.floor(sec))
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function flag_status(team)
    local f = st.flags[team]
    if not f then return "…" end
    if f.state == "home" then return S("home") end
    if f.state == "carried" then return S("carried by @1", f.carrier) end
    return S("dropped (@1 s)", math.ceil(DROP_RETURN - (now() - f.drop_t)))
end

local function flag_world_pos(team)
    local f = st.flags[team]
    if not f then return nil end
    if f.state == "carried" then
        local p = minetest.get_player_by_name(f.carrier)
        local fi = p and doggiowars.get_player_fighter(p)
        return fi and fi.object:get_pos()
    end
    return f.pos
end

local function update_hud(player)
    local name = player:get_player_name()
    local my = teams.of(name)
    local t = now()
    local line1
    if st.phase == "build" then
        line1 = S("BUILD PHASE @1 — fortify your vault!", clock(st.build_end - t))
    elseif st.phase == "end" then
        line1 = S("MATCH OVER")
    else
        line1 = clock(st.t_end - t)
    end
    local text = teams.colorize("red", S("RED") .. " " .. st.caps.red) .. "  :  "
        .. teams.colorize("blue", st.caps.blue .. " " .. S("BLUE"))
        .. "     " .. line1 .. "\n"
        .. S("Your flag: @1   Enemy flag: @2",
            flag_status(my or "red"), flag_status(teams.other(my or "red")))
    if not hud_on[name] then
        hud.add(player, "ctf", {type = "text", position = {x = 0.5, y = 0.11},
            alignment = {x = 0, y = 1}, number = 0xFFFFFF, size = {x = 1, y = 0},
            text = text, z_index = 60})
        for _, ft in ipairs(teams.ORDER) do
            hud.add(player, "ctf_flag_" .. ft, {type = "waypoint",
                name = ft == my and S("YOUR FLAG") or S("ENEMY FLAG"),
                text = " m", precision = 1, number = teams.DEF[ft].num,
                world_pos = flag_world_pos(ft) or {x = 0, y = -1e4, z = 0},
                z_index = 41})
        end
        if my and st.bases[my] and st.bases[my].pad then
            hud.add(player, "ctf_pad", {type = "waypoint", name = S("YOUR PAD"),
                text = " m", precision = 1, number = 0xFFD75E,
                world_pos = st.bases[my].pad, z_index = 41})
        end
        hud_on[name] = my or true
    else
        hud.set(player, "ctf", {text = text})
        for _, ft in ipairs(teams.ORDER) do
            local wp = flag_world_pos(ft)
            if wp then hud.set(player, "ctf_flag_" .. ft, {world_pos = wp}) end
        end
    end
end

local function clear_hud(player)
    for _, k in ipairs({"ctf", "ctf_flag_red", "ctf_flag_blue", "ctf_pad", "ctf_out"}) do
        hud.remove_key(player, k)
    end
    hud_on[player:get_player_name()] = nil
end

---------------------------------------------------------------------------
-- Vlajky: zvednout, předat, upustit, vrátit, donést
---------------------------------------------------------------------------

local function set_carrier_limits(name, on)
    local p = minetest.get_player_by_name(name)
    local f = p and doggiowars.get_player_fighter(p)
    if not f then return end
    f.speed_cap = on and CARRIER_SPEED or nil
    f.no_tricks = on or nil
    if on then f.boost_time = 0 f.trick = nil end
end

local function drop_flag(team, pos)
    local f = st.flags[team]
    if not f or f.state ~= "carried" then return end
    set_carrier_limits(f.carrier, false)
    f.state, f.carrier, f.drop_t = "dropped", nil, now()
    f.pos = vector.round(pos)
    minetest.chat_send_all(S("Flag of team @1 was dropped!", team_label(team)))
end

local function return_flag(team, by)
    local f = st.flags[team]
    if f.carrier then set_carrier_limits(f.carrier, false) end
    remove_flag_obj(f)
    f.state, f.carrier, f.drop_t = "home", nil, nil
    f.pos = vector.copy(st.bases[team].home)
    if by then
        pdata(by).returns = pdata(by).returns + 1
        award(by, POINTS.ret, S("flag returned"))
        minetest.chat_send_all(S("@1 returned the flag of team @2.", by, team_label(team)))
    else
        minetest.chat_send_all(S("Flag of team @1 is back home.", team_label(team)))
    end
end

local function pick_flag(team, name)
    local f = st.flags[team]
    local from_home = f.state == "home"
    f.state, f.carrier = "carried", name
    remove_flag_obj(f)
    set_carrier_limits(name, true)
    if from_home then award(name, POINTS.pickup, S("flag taken")) end
    minetest.chat_send_all(S("@1 has the flag of team @2!", name, team_label(team)))
    minetest.sound_play("dw_impact_crystal", {gain = 0.8}, true)
end

local end_match

local function capture(name)
    local my = teams.of(name)
    local enemy = teams.other(my)
    st.caps[my] = st.caps[my] + 1
    local d = pdata(name)
    d.caps = d.caps + 1
    award(name, POINTS.capture, S("CAPTURE!"))
    local p = minetest.get_player_by_name(name)
    local ppos = p and p:get_pos()
    for _, mate in ipairs(teams.players(my)) do
        local mn = mate:get_player_name()
        if mn ~= name and ppos and vector.distance(mate:get_pos(), ppos) < 80 then
            award(mn, POINTS.capture_assist, S("capture assist"))
        end
    end
    return_flag(enemy)
    minetest.chat_send_all(S("@1 captured the flag! @2 @3 : @4 @5", name,
        S("RED"), st.caps.red, st.caps.blue, S("BLUE")))
    for _, pl in ipairs(minetest.get_connected_players()) do
        hud.flash(pl, S("@1 SCORES!", teams.DEF[my].label), teams.DEF[my].num)
    end
    if st.caps[my] >= CAPS_TO_WIN then end_match() end
end

local handover_t = {}

local function flag_tick()
    for _, team in ipairs(teams.ORDER) do
        local f = st.flags[team]
        if f then
            ensure_flag_obj(team)
            if f.state == "dropped" and now() - f.drop_t > DROP_RETURN then
                return_flag(team)
            elseif f.state == "carried" then
                local p = minetest.get_player_by_name(f.carrier)
                local fi = p and doggiowars.get_player_fighter(p)
                if not fi then
                    -- nosič mezi smrtí a respawnem / odpojený
                    drop_flag(team, (p and p:get_pos()) or f.pos)
                else
                    local pos = fi.object:get_pos()
                    f.pos = pos
                    set_carrier_limits(f.carrier, true)
                    -- stopa v barvě vlajky
                    minetest.add_particle({pos = pos, expirationtime = 1.2,
                        size = 4, glow = 14, velocity = {x = 0, y = 1, z = 0},
                        texture = "doggiowars_particle_engine.png^[colorize:"
                            .. teams.DEF[team].color .. ":230"})
                    local my = teams.of(f.carrier)
                    local base = st.bases[my]
                    -- donesení na vlastní plošinu, když je vlastní vlajka doma
                    if base and base.pad and st.flags[my].state == "home"
                            and vector.distance(pos, base.pad) < CAP_R then
                        local who = f.carrier
                        set_carrier_limits(who, false)
                        capture(who)
                        if not st then return end
                    else
                        -- předání: ponorka → stíhačka spoluhráče poblíž
                        local carrier = f.carrier
                        if doggiowars.get_mode(carrier) == "sub"
                                and now() - (handover_t[team] or 0) > 2 then
                            for _, mate in ipairs(teams.players(my)) do
                                local mn = mate:get_player_name()
                                local mf = doggiowars.get_player_fighter(mate)
                                if mn ~= carrier and mf
                                        and doggiowars.get_mode(mn) ~= "sub"
                                        and vector.distance(mf.object:get_pos(), pos) < HANDOVER_R then
                                    set_carrier_limits(carrier, false)
                                    f.carrier = mn
                                    set_carrier_limits(mn, true)
                                    handover_t[team] = now()
                                    minetest.chat_send_all(S("@1 passed the flag to @2.", carrier, mn))
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if st.phase ~= "play" then return end
    -- zvednutí / vrácení dotykem
    for _, p in ipairs(minetest.get_connected_players()) do
        local name = p:get_player_name()
        local fi = doggiowars.get_player_fighter(p)
        local my = teams.of(name)
        if fi and my then
            local pos = fi.object:get_pos()
            for _, team in ipairs(teams.ORDER) do
                local f = st.flags[team]
                if f and f.state ~= "carried" and vector.distance(pos, f.pos) < PICK_R then
                    if team ~= my then
                        local busy = false
                        for _, t2 in ipairs(teams.ORDER) do
                            if st.flags[t2] and st.flags[t2].carrier == name then busy = true end
                        end
                        if not busy then pick_flag(team, name) end
                    elseif f.state == "dropped" then
                        return_flag(team, name)
                    end
                end
            end
        end
    end
end

---------------------------------------------------------------------------
-- Hranice arény
---------------------------------------------------------------------------

local out_since = {}

local function arena_tick(dtime)
    for _, p in ipairs(minetest.get_connected_players()) do
        local name = p:get_player_name()
        local fi = doggiowars.get_player_fighter(p)
        local pos = fi and fi.object:get_pos()
        if pos then
            local dx, dz = pos.x - st.center.x, pos.z - st.center.z
            if dx * dx + dz * dz > st.radius * st.radius then
                out_since[name] = out_since[name] or now()
                local left = OUT_GRACE - (now() - out_since[name])
                hud.add(p, "ctf_out", {type = "text", position = {x = 0.5, y = 0.5},
                    alignment = {x = 0, y = 0}, number = 0xFF5A4E, size = {x = 2, y = 0},
                    text = S("OUT OF THE ARENA — turn back! @1", math.max(0, math.ceil(left))),
                    z_index = 90})
                if left <= 0 then fi:damage_fighter(10 * dtime, true) end
            elseif out_since[name] then
                out_since[name] = nil
                hud.remove_key(p, "ctf_out")
            end
        end
    end
end

---------------------------------------------------------------------------
-- Start / konec
---------------------------------------------------------------------------

local spawned_at = {}
local function spawned_at_reset(name)
    spawned_at[name] = now()
end

local function all_to_base()
    for _, p in ipairs(minetest.get_connected_players()) do
        local name = p:get_player_name()
        local base = st.bases[teams.of(name)]
        if base then
            local sp, yaw = base_spawn(base)
            if doggiowars.get_player_fighter(p) then
                doggiowars.fly_player_to(p, sp, yaw)
            end
            spawned_at_reset(name)
            pdata(name)
        end
    end
end

function ctf.start(starter)
    if st then return false, S("A match is already running.") end
    local index = storage:get_int("arena_index") + 1
    local a, b, dist = pick_arena(index)
    if not a then
        -- zkusit další buňky, než to vzdát
        for i = index + 1, index + 5 do
            a, b, dist = pick_arena(i)
            if a then index = i break end
        end
    end
    if not a then return false, S("No suitable pair of islands found.") end
    storage:set_int("arena_index", index)

    st = {
        token = math.random(1, 1e9), phase = "prepare", players = {},
        caps = {red = 0, blue = 0}, flags = {}, bases = {},
        center = {x = (a.x + b.x) / 2, z = (a.z + b.z) / 2},
        radius = dist / 2 + ARENA_PAD, started = os.time(),
        index = index, starter = starter,
    }
    teams.shuffle()
    fortify.reset_scrap()
    local ready = 0
    local function on_ready()
        ready = ready + 1
        if ready < 2 or not st then return end
        st.phase = "build"
        st.build_end = now() + BUILD_TIME
        st.t_end = st.build_end + MATCH_TIME
        all_to_base()
        minetest.chat_send_all(minetest.colorize("#FFD75E", S("CAPTURE THE FLAG!"))
            .. " " .. S("Arena #@1: @2 vs @3, @4 m apart. First to @5 flags.",
                index, a.biome.name, b.biome.name, math.floor(dist), CAPS_TO_WIN))
        minetest.chat_send_all(S("@1 s to build: submarine + place button. "
            .. "Your flag sits in a vault inside your island. Bring the enemy "
            .. "flag to YOUR PAD above your island.", BUILD_TIME))
        for _, fn in ipairs(ctf.start_hooks) do fn(st) end
    end
    prepare_base("red", a, b, on_ready)
    prepare_base("blue", b, a, on_ready)
    minetest.chat_send_all(S("Preparing the arena..."))
    return true
end

local function result_table()
    local red_pts, blue_pts = 0, 0
    for _, d in pairs(st.players) do
        if d.team == "red" then red_pts = red_pts + d.points
        elseif d.team == "blue" then blue_pts = blue_pts + d.points end
    end
    local winner
    if st.caps.red ~= st.caps.blue then
        winner = st.caps.red > st.caps.blue and "red" or "blue"
    elseif red_pts ~= blue_pts then
        winner = red_pts > blue_pts and "red" or "blue"
    end
    local list = {}
    for name, d in pairs(st.players) do
        if winner and d.team == winner then d.points = math.floor(d.points * 1.5) end
        list[#list + 1] = {name = name, team = d.team, points = d.points,
            kills = d.kills, deaths = d.deaths, caps = d.caps, returns = d.returns}
    end
    table.sort(list, function(x, y) return x.points > y.points end)
    return {
        arena = st.index, started = st.started, ended = os.time(),
        caps = {red = st.caps.red, blue = st.caps.blue},
        team_points = {red = red_pts, blue = blue_pts},
        winner = winner, players = list,
    }
end

-- fn(st) / fn(result) — dw_stats posílá výsledek do Supabase
ctf.start_hooks = {}
ctf.end_hooks = {}

end_match = function()
    if not st or st.phase == "end" then return end
    st.phase = "end"
    local res = result_table()
    local head = res.winner
        and S("Team @1 wins!", team_label(res.winner)) or S("Draw!")
    local lines = {minetest.colorize("#FFD75E", S("MATCH OVER")) .. "  " .. head
        .. "  " .. S("RED") .. " " .. res.caps.red .. " : " .. res.caps.blue .. " " .. S("BLUE")}
    for i = 1, math.min(3, #res.players) do
        local r = res.players[i]
        lines[#lines + 1] = string.format("  %d. %s — %d (%d/%d, %d)", i,
            teams.colorize(r.team, r.name), r.points, r.kills, r.deaths, r.caps)
    end
    minetest.chat_send_all(table.concat(lines, "\n"))
    for _, fn in ipairs(ctf.end_hooks) do fn(res) end
    local token = st.token
    minetest.after(END_PAUSE, function()
        if st and st.token == token then ctf.stop(true) end
    end)
end

function ctf.stop(quiet)
    if not st then return false, S("No match is running.") end
    for _, team in ipairs(teams.ORDER) do
        local f = st.flags[team]
        if f then
            if f.carrier then set_carrier_limits(f.carrier, false) end
            remove_flag_obj(f)
        end
    end
    for _, p in ipairs(minetest.get_connected_players()) do clear_hud(p) end
    st = nil
    out_since = {}
    if not quiet then minetest.chat_send_all(S("The match was stopped.")) end
    return true
end

---------------------------------------------------------------------------
-- Napojení na zbytek hry
---------------------------------------------------------------------------

teams.locked = ctf.running

table.insert(doggiowars.kill_hooks, function(victim, killer, pos)
    if not st or st.phase == "prepare" then return end
    local vd = pdata(victim)
    vd.deaths = vd.deaths + 1
    local was_carrier = false
    for _, team in ipairs(teams.ORDER) do
        local f = st.flags[team]
        if f and f.carrier == victim then
            was_carrier = true
            drop_flag(team, pos or f.pos)
        end
    end
    if killer and teams.of(killer) ~= teams.of(victim) then
        local kd = pdata(killer)
        kd.kills = kd.kills + 1
        local my = teams.of(killer)
        local home = st.flags[my] and st.bases[my] and st.bases[my].home
        if was_carrier then
            award(killer, POINTS.kill_carrier, S("carrier down"))
        elseif home and pos and vector.distance(pos, home) < 100 then
            award(killer, POINTS.kill_defend, S("defense"))
        else
            award(killer, POINTS.kill, S("kill"))
        end
    end
end)

-- respawn ve vlnách na vlastní základně
doggiowars.respawn_hook = function(name)
    if not st or st.phase == "prepare" then return nil end
    local base = st.bases[teams.of(name)]
    if not base then return nil end
    local t = now()
    local delay = WAVE - (t % WAVE)
    if delay < 3 then delay = delay + WAVE end
    return {delay = delay, pos = base.spawn, yaw = base.yaw}
end

table.insert(doggiowars.mount_hooks, function(player, obj, ent)
    if not st then return end
    ent.iframes = SPAWN_PROTECT
    spawned_at[player:get_player_name()] = now()
end)

doggiowars.mode_switch_check = function(name, new)
    if not st or st.phase == "prepare" then return true end
    for _, team in ipairs(teams.ORDER) do
        local f = st.flags[team]
        if f and f.carrier == name then
            return false, S("You cannot switch mode while carrying the flag.")
        end
    end
    if now() - (spawned_at[name] or 0) < 6 then return true end
    local base = st.bases[teams.of(name)]
    local p = minetest.get_player_by_name(name)
    local fi = p and doggiowars.get_player_fighter(p)
    local pos = fi and fi.object:get_pos()
    if base and pos and (vector.distance(pos, base.spawn) < MODE_SWITCH_R
            or (base.pad and vector.distance(pos, base.pad) < MODE_SWITCH_R)) then
        return true
    end
    return false, S("During a match you can switch mode only at your base "
        .. "or right after respawning.")
end

table.insert(fortify.build_checks, function(name, pos)
    if not st then return true end
    for _, team in ipairs(teams.ORDER) do
        local home = st.bases[team] and st.bases[team].home
        if home and vector.distance(pos, home) < NO_BUILD_FLAG_R then
            return false, S("Too close to a flag")
        end
    end
    return true
end)

table.insert(fortify.absorb_hooks, function(owner)
    if not st or not owner or owner == "" then return end
    local d = pdata(owner)
    if d.absorb < POINTS.absorb_cap then
        d.absorb = d.absorb + POINTS.absorb
        d.points = d.points + POINTS.absorb
    end
end)

table.insert(fortify.shield_down_hooks, function(shooter)
    if st and shooter then award(shooter, POINTS.shield, S("shield destroyed")) end
end)

-- pozdní příchozí: rovnou na základnu svého týmu
teams.change_hooks[#teams.change_hooks + 1] = function(name, new, old)
    if not st then return end
    if not new then
        -- odchod: nosič upustí vlajku
        for _, team in ipairs(teams.ORDER) do
            local f = st.flags[team]
            if f and f.carrier == name then drop_flag(team, f.pos) end
        end
        return
    end
    pdata(name)
end

minetest.register_on_joinplayer(function(player)
    if not st or st.phase == "prepare" then return end
    local name = player:get_player_name()
    minetest.after(3, function()
        local p = minetest.get_player_by_name(name)
        local base = st and st.bases[teams.of(name)]
        if p and base then
            doggiowars.fly_player_to(p, base.spawn, base.yaw)
            minetest.chat_send_player(name, S("A Capture the Flag match is on. "
                .. "You are on team @1.", team_label(teams.of(name))))
        end
    end)
end)

minetest.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    hud_on[name], out_since[name], spawned_at[name] = nil, nil, nil
end)

-- během zápasu žádné teleporty
local BLOCKED = {island = true, ["goto"] = true, home = true, fly = true,
    respawn_fighter = true, race = true}
minetest.register_on_chatcommand(function(name, command)
    if st and BLOCKED[command] then
        minetest.chat_send_player(name, S("Not during a match."))
        return true
    end
end)

local function map_dots(viewer)
    if not st then return {} end
    local out = {}
    for _, team in ipairs(teams.ORDER) do
        local wp = flag_world_pos(team)
        if wp then
            out[#out + 1] = {pos = wp, color = teams.DEF[team].color, size = 14}
        end
        local base = st.bases[team]
        if base and base.pad then
            out[#out + 1] = {pos = base.pad, color = "#ffd75e", size = 6}
        end
    end
    return out
end
table.insert(doggiowars.map_dot_sources, map_dots)

---------------------------------------------------------------------------
-- Hlavní smyčka + automatický start na serveru
---------------------------------------------------------------------------

local AUTOSTART = minetest.settings:get_bool("dw_ctf_autostart", false)
local MIN_PLAYERS = tonumber(minetest.settings:get("dw_ctf_min_players")) or 4
local auto_at = nil

local acc, slow = 0, 0
minetest.register_globalstep(function(dtime)
    acc = acc + dtime
    if acc < 0.2 then return end
    local step = acc
    acc = 0

    if not st then
        if AUTOSTART then
            local n = #minetest.get_connected_players()
            if n >= MIN_PLAYERS then
                if not auto_at then
                    auto_at = now() + 30
                    minetest.chat_send_all(S("@1 pilots online — Capture the Flag "
                        .. "starts in 30 s.", n))
                elseif now() >= auto_at then
                    auto_at = nil
                    ctf.start()
                end
            else
                auto_at = nil
            end
        end
        return
    end
    if st.phase == "prepare" then return end

    local t = now()
    if st.phase == "build" and t >= st.build_end then
        st.phase = "play"
        minetest.chat_send_all(minetest.colorize("#FFD75E", S("GO! Flags are live.")))
        for _, p in ipairs(minetest.get_connected_players()) do
            hud.flash(p, S("GO!"), 0xFFD75E)
        end
    end
    if st.phase == "play" and t >= st.t_end then
        end_match()
    end
    if st.phase ~= "end" then
        flag_tick()
        if not st then return end
        arena_tick(step)
    end
    slow = slow + step
    if slow >= 0.5 then
        slow = 0
        for _, p in ipairs(minetest.get_connected_players()) do
            update_hud(p)
        end
    end
end)

minetest.register_chatcommand("ctf", {
    description = S("Capture the Flag: /ctf start | stop | status | rules"),
    params = "start|stop|status|rules",
    func = function(name, param)
        param = (param or ""):lower():gsub("%s+", "")
        if param == "start" then
            local n = #minetest.get_connected_players()
            if n < 2 and not minetest.check_player_privs(name, {server = true}) then
                return false, S("Capture the Flag needs at least 2 pilots.")
            end
            return ctf.start(name)
        elseif param == "stop" then
            if not minetest.check_player_privs(name, {server = true}) then
                return false, S("Only the server admin can stop a match.")
            end
            return ctf.stop()
        elseif param == "rules" or param == "" then
            return true, S("Capture the Flag: each team's flag sits in a vault "
                .. "inside its island — shoot a tunnel to it. Touch the enemy flag to "
                .. "take it, bring it to YOUR PAD above your island while your own flag "
                .. "is home. A submarine carrying the flag passes it to a teammate's "
                .. "fighter just by getting close. Carriers are slower and cannot "
                .. "boost. Touch your dropped flag to return it. First to @1 flags or "
                .. "most flags after @2 minutes.", CAPS_TO_WIN, MATCH_TIME / 60)
        end
        if not st then return true, S("No match is running.") end
        return true, S("RED") .. " " .. st.caps.red .. " : " .. st.caps.blue .. " "
            .. S("BLUE") .. " — " .. st.phase
    end,
})
