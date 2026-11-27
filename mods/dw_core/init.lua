-- doggiowars/init.lua
-- DoggioWars — Voxel dogfight on aerial islands
-- Luanti mod entry point

doggiowars = {}

-- Sdílené letové konstanty (čtou je vehicle.lua, tricks.lua, rabbit.lua, race.lua)
doggiowars.const = {
    SPEED_MAX    = 40,      -- m/s
    SPEED_MIN    = 5,       -- stall speed
    TURN_SPEED   = 1.5,     -- rad/s (rychlost otáčení za zaměřovačem)

    -- Levá páčka = knipl do náklonu, ne otočka. Zatáčí zlomkem rychlosti
    -- pohledu, zato se do zatáčky pořádně položí. Náklon horizontu Luanti
    -- neumí, takže ten pocit nese natočení trupu + úklon kamery (eye-lean).
    BANK_TURN    = 0.35,    -- násobek TURN_SPEED při zatáčení páčkou
    BANK_ROLL    = 1.05,    -- rad (~60°) při plné výchylce páčky
    BANK_ROLL_MAX = 2.2,    -- rad (~126°) strop pro náklon i s dotáčením

    PITCH_RATE   = 1.2,     -- rad/s
    PITCH_MAX    = 0.6,     -- max pitch angle
    PITCH_DECAY  = 0.8,     -- pitch return-to-center rate
    ROLL_SPEED   = 1.8,     -- rad/s
    ROLL_MAX     = math.pi,
    ROLL_DECAY   = 1.5,     -- roll auto-level rate
    SPAWN_HEIGHT = 300,     -- výška spawnu / respawnu

    -- Režim ponorky (/mode) — 5DoF hover
    SUB_SPEED      = 20,    -- m/s max tah dopředu/dozadu
    SUB_STRAFE     = 14,    -- m/s max úkrok do stran
    SUB_VERT_SPEED = 12,    -- m/s max stoupání/klesání
    SUB_ACCEL      = 25,    -- m/s^2 dojezd k cílové rychlosti (i brzda)
    SUB_PITCH_MAX  = 0.9,   -- rad clamp sklonu trupu (strmější než PITCH_MAX)
}

local MP = minetest.get_modpath("dw_core")

-- Load modules in dependency order
dofile(MP .. "/version.lua")    -- Verze + co je nového (chat po připojení, /version)
dofile(MP .. "/nodes.lua")      -- Custom blocks (must be first for content IDs)
dofile(MP .. "/biomes.lua")     -- Biome definitions
dofile(MP .. "/mapgen.lua")     -- Island generator
dofile(MP .. "/decorate.lua")   -- Post-gen decoration (trees, mushrooms, etc.)
dofile(MP .. "/hud.lua")        -- HUD (statbary, flash, race widgety)
dofile(MP .. "/tricks.lua")     -- Vstupní komba a skriptované triky
dofile(MP .. "/vehicle.lua")    -- Fighter plane entity
dofile(MP .. "/weapons.lua")    -- Projectiles, explosions, damage
dofile(MP .. "/headlight.lua")  -- Světlomet: kužel světla v tunelech
dofile(MP .. "/rabbit.lua")     -- Zajíc — AI loď pro chrtí závod
dofile(MP .. "/monsters.lua")   -- Dekorativní monstra (draci, velryba, ...)
dofile(MP .. "/music.lua")      -- Témata ostrovů + smyčky bytostí
dofile(MP .. "/map.lua")        -- Celoobrazovková mapa světa (Z / /map)
dofile(MP .. "/race.lua")       -- Chrtí závod: trať, tunely, checkpointy
dofile(MP .. "/sky.lua")        -- Sky, clouds, fog
dofile(MP .. "/teams.lua")      -- Týmy, značky spoluhráčů, /q, /who, /fly
dofile(MP .. "/fortify.lua")    -- Opevnění z ponorky: plát, štít, mina, flak
dofile(MP .. "/ctf.lua")        -- Capture The Flag

-- Gamepad se zapíná deklarativně přes minetest.conf HRY (enable_joysticks,
-- joystick_deadzone) — hra smí posouvat výchozí hodnoty nastavení, takže
-- tady už nemusí být žádný zápis do hráčova configu. Zbývá jen připomenout
-- DualShock, protože joystick_type je vlastnost hardwaru a uhodnout ho
-- nejde (viz GAMEPAD.md).
local S = minetest.get_translator("dw_core")

local function controls_hint(name)
    local info = minetest.get_player_window_information(name)
    if info and info.touch_controls then
        -- Dotyk: tlačítka střelby/boostu dává minetest.conf hry
        -- (touch_interaction_style = buttons_crosshair)
        minetest.chat_send_player(name, S("Touch: left joystick = thrust and bank, "
            .. "drag = aim, dig button = shoot (hold), place button = boost, "
            .. "jump/sneak = up/down, tap a hotbar slot = fighter/submarine."))
        return
    end
    -- has(), ne get() — get() vrací i enginový default ("auto"), takže by
    -- podmínka platila vždycky a hláška by nevyskočila nikdy
    local s = minetest.settings
    if s.has and s:has("joystick_type") then return end
    minetest.chat_send_player(name,
        "Gamepad: PS4/PS5 DualShock needs Settings -> Controls -> Gamepads "
        .. "-> Joystick type = ps5. Xbox works on 'auto'. See GAMEPAD.md.")
end

minetest.register_on_joinplayer(function(player)
    -- Okno klienta (a s ním touch_controls) chodí až chvíli po připojení
    local name = player:get_player_name()
    minetest.after(2, function()
        if minetest.get_player_by_name(name) then controls_hint(name) end
    end)
end)

minetest.log("action", "[doggiowars] Mod loaded successfully")
