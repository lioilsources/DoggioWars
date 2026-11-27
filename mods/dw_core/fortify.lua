-- dw_core/fortify.lua
-- Opevnění pro obránce. Staví se z PONORKY tlačítkem "pokládat"
-- (pravé tlačítko myši / L2 / dotykové tlačítko) — v ponorce je boost
-- vypnutý, takže tlačítko je volné. Co se staví, vybírá /build.
--
--   plát    — pancéřový blok, vydrží 3 zásahy, kulka jím nevyvrtá tunel
--   štít    — generátor: v okruhu SHIELD_R nejde terén prostřelit, dokud
--             ho někdo nerozstřílí (10 zásahů); jeden na tým
--   mina    — balon, vybuchne u rychlého nepřítele (stíhačka), pomalá
--             ponorka propluje; jde sestřelit
--   flak    — věž, střílí na nepřátele do 70 m s předstihem; výkrut
--             (barrel roll) se jí vyhne
--
-- Platí se týmovým šrotem: přibývá časem a za sestřely. Pro jednoho hráče
-- je to totéž, jen bez soupeře.

local S = minetest.get_translator("dw_core")
local hud = doggiowars.hud
local teams = doggiowars.teams

local fortify = {}
doggiowars.fortify = fortify

local SCRAP_START   = 40
local SCRAP_MAX     = 80
local SCRAP_REGEN   = 15      -- s na +1
local SCRAP_KILL    = 3
local BUILD_RANGE   = 20      -- m od ponorky
local BUILD_COOLDOWN = 0.35
local PLATE_HP      = 3
local SHIELD_HP     = 10
local SHIELD_R      = 12
local MINE_TRIGGER  = 5
local MINE_BLAST    = 7
local MINE_DAMAGE   = 40
local MINE_MIN_SPEED = 12     -- pomalejší (ponorka) minu nespustí
local FLAK_RANGE    = 70
local FLAK_PERIOD   = 0.6
local FLAK_HP       = 4

fortify.KINDS = {
    plate  = {cost = 1,  label = S("Armor plate")},
    shield = {cost = 15, label = S("Shield generator")},
    mine   = {cost = 5,  label = S("Balloon mine")},
    flak   = {cost = 20, label = S("Flak turret")},
}
fortify.ORDER = {"plate", "mine", "flak", "shield"}

local scrap = {red = SCRAP_START, blue = SCRAP_START}
fortify.scrap = scrap

function fortify.reset_scrap()
    scrap.red, scrap.blue = SCRAP_START, SCRAP_START
end

local function add_scrap(team, n)
    if team and scrap[team] then
        scrap[team] = math.max(0, math.min(SCRAP_MAX, scrap[team] + n))
    end
end
fortify.add_scrap = add_scrap

-- fn(owner_name, kind) — ctf.lua počítá body za pohlcené zásahy
fortify.absorb_hooks = {}
local function absorbed(owner, kind)
    for _, fn in ipairs(fortify.absorb_hooks) do fn(owner, kind) end
end
-- fn(shooter_name, owner_team) — zničený generátor štítu
fortify.shield_down_hooks = {}

---------------------------------------------------------------------------
-- Pancéřový plát (node, život v metadatech)
---------------------------------------------------------------------------

local function plate_hit(pos, shooter)
    local meta = minetest.get_meta(pos)
    local hp = meta:get_int("hp")
    if hp <= 0 then hp = PLATE_HP end
    local owner = meta:get_string("owner")
    local team = meta:get_string("team")
    -- vlastní tým plát neničí (jinak by se dalo zazdít vlastní a pak
    -- vlastní rozstřílet)
    if shooter and teams.of(shooter) == team then return end
    hp = hp - 1
    absorbed(owner, "plate")
    if hp <= 0 then
        minetest.remove_node(pos)
        minetest.sound_play("dw_impact_metal", {pos = pos, gain = 0.9,
            max_hear_distance = 200}, true)
    else
        meta:set_int("hp", hp)
        meta:set_string("infotext", S("Armor plate (@1/@2)", hp, PLATE_HP))
    end
end

for _, t in ipairs(teams.ORDER) do
    local d = teams.DEF[t]
    minetest.register_node(":doggiowars:armor_plate_" .. t, {
        description = S("Armor plate"),
        tiles = {"doggiowars_basalt.png^[colorize:" .. d.tint .. ":70"
            .. "^[colorize:#c8d2dc:40"},
        paramtype = "light",
        light_source = 3,
        groups = {dw_fort = 1, not_in_creative_inventory = 1},
        sounds = dw_nodes.node_sound_stone_defaults(),
        drop = "",
        diggable = false,
        _dw_on_bullet = plate_hit,
    })
end

---------------------------------------------------------------------------
-- Generátor štítu (node; seznam živých generátorů se drží v paměti a po
-- načtení bloku ho obnoví LBM)
---------------------------------------------------------------------------

local shields = {}     -- hash → {pos, team}
fortify.shields = shields

function doggiowars.is_shielded(pos)
    local r2 = SHIELD_R * SHIELD_R
    for _, sh in pairs(shields) do
        local dx, dy, dz = pos.x - sh.pos.x, pos.y - sh.pos.y, pos.z - sh.pos.z
        if dx * dx + dy * dy + dz * dz <= r2 then return true end
    end
    return false
end

local function shield_count(team)
    local n = 0
    for _, sh in pairs(shields) do
        if sh.team == team then n = n + 1 end
    end
    return n
end

local function shield_register(pos, team)
    shields[minetest.hash_node_position(pos)] = {pos = vector.copy(pos), team = team}
end

local function shield_hit(pos, shooter)
    local meta = minetest.get_meta(pos)
    local team = meta:get_string("team")
    if shooter and teams.of(shooter) == team then return end
    local hp = meta:get_int("hp")
    if hp <= 0 then hp = SHIELD_HP end
    hp = hp - 1
    absorbed(meta:get_string("owner"), "shield")
    if hp <= 0 then
        minetest.remove_node(pos)
        for _, fn in ipairs(fortify.shield_down_hooks) do fn(shooter, team) end
        minetest.chat_send_all(S("Shield of team @1 is down!",
            teams.colorize(team, teams.DEF[team].label)))
        doggiowars.explode_voxels(pos, 3, "crystal")
    else
        meta:set_int("hp", hp)
        meta:set_string("infotext", S("Shield generator (@1/@2)", hp, SHIELD_HP))
    end
end

for _, t in ipairs(teams.ORDER) do
    local d = teams.DEF[t]
    minetest.register_node(":doggiowars:shield_gen_" .. t, {
        description = S("Shield generator"),
        tiles = {"doggiowars_crystal.png^[colorize:" .. d.tint .. ":120"},
        paramtype = "light",
        light_source = 12,
        groups = {dw_fort = 1, not_in_creative_inventory = 1},
        sounds = dw_nodes.node_sound_glass_defaults(),
        drop = "",
        diggable = false,
        _dw_on_bullet = shield_hit,
        _dw_team = t,
        on_destruct = function(pos)
            shields[minetest.hash_node_position(pos)] = nil
        end,
    })
end

minetest.register_lbm({
    label = "DoggioWars: register shield generators",
    name = "dw_core:shield_register",
    nodenames = {"doggiowars:shield_gen_red", "doggiowars:shield_gen_blue"},
    run_at_every_load = true,
    action = function(pos, node)
        shield_register(pos, minetest.registered_nodes[node.name]._dw_team)
    end,
})

-- viditelná bublina: pár jisker na povrchu koule, jen když je někdo blízko
local bubble_acc = 0
minetest.register_globalstep(function(dtime)
    bubble_acc = bubble_acc + dtime
    if bubble_acc < 0.5 then return end
    bubble_acc = 0
    for hash, sh in pairs(shields) do
        if minetest.get_node_or_nil(sh.pos) == nil then
            -- blok se uvolnil z paměti; LBM ho po načtení vrátí
            shields[hash] = nil
        else
            local near = false
            for _, p in ipairs(minetest.get_connected_players()) do
                if vector.distance(p:get_pos(), sh.pos) < 250 then near = true break end
            end
            if near then
                local d = teams.DEF[sh.team] or teams.DEF.red
                for _ = 1, 10 do
                    local v = vector.normalize({x = math.random() - 0.5,
                        y = math.random() - 0.5, z = math.random() - 0.5})
                    minetest.add_particle({
                        pos = vector.add(sh.pos, vector.multiply(v, SHIELD_R)),
                        expirationtime = 0.8, size = 2.5, glow = 12,
                        texture = "doggiowars_particle_engine.png^[colorize:"
                            .. d.color .. ":220",
                    })
                end
            end
        end
    end
end)

---------------------------------------------------------------------------
-- Balonová mina (entita)
---------------------------------------------------------------------------

local function blast(pos, owner, team)
    doggiowars.explode_voxels(pos, 2, "crash")
    for _, obj in ipairs(minetest.get_objects_inside_radius(pos, MINE_BLAST)) do
        local ent = obj:get_luaentity()
        if ent and ent.name == "doggiowars:fighter" and not ent.is_dead
                and teams.of(ent.pilot_name) ~= team then
            ent:damage_fighter(MINE_DAMAGE, false, owner)
        end
    end
end

minetest.register_entity(":doggiowars:mine", {
    initial_properties = {
        visual = "sprite",
        textures = {"doggiowars_map_dot.png"},
        visual_size = {x = 1.6, y = 1.6},
        physical = false,
        pointable = true,
        selectionbox = {-0.7, -0.7, -0.7, 0.7, 0.7, 0.7},
        glow = 8,
        static_save = false,
    },
    _owner = nil, _team = nil, _t = 0,

    _setup = function(self, owner, team)
        self._owner, self._team = owner, team
        self._base = self.object:get_pos()
        local d = teams.DEF[team] or teams.DEF.red
        self.object:set_properties({
            textures = {"doggiowars_map_dot.png^[colorize:" .. d.color .. ":200"},
            nametag = "✸", nametag_color = d.color,
        })
    end,

    _boom = function(self, by)
        if self._gone then return end
        self._gone = true
        local pos = self.object:get_pos()
        if pos then blast(pos, by or self._owner, self._team) end
        self.object:remove()
    end,

    _dw_on_bullet = function(self, shooter)
        if shooter and teams.of(shooter) == self._team then return false end
        self:_boom(shooter)
        return true
    end,

    on_step = function(self, dtime)
        self._t = self._t + dtime
        -- houpání na laně
        if self._base then
            self.object:set_pos({x = self._base.x,
                y = self._base.y + math.sin(self._t * 1.3) * 0.4, z = self._base.z})
        end
        self._scan = (self._scan or 0) - dtime
        if self._scan > 0 then return end
        self._scan = 0.15
        if not self._team then self.object:remove() return end
        local pos = self.object:get_pos()
        for _, obj in ipairs(minetest.get_objects_inside_radius(pos, MINE_TRIGGER)) do
            local ent = obj:get_luaentity()
            if ent and ent.name == "doggiowars:fighter" and not ent.is_dead
                    and teams.of(ent.pilot_name) ~= self._team
                    and (ent.speed or 0) >= MINE_MIN_SPEED then
                self:_boom()
                return
            end
        end
    end,
})

---------------------------------------------------------------------------
-- Flak věž (entita)
---------------------------------------------------------------------------

minetest.register_entity(":doggiowars:flak", {
    initial_properties = {
        visual = "cube",
        textures = {"doggiowars_basalt.png"},
        visual_size = {x = 1.6, y = 1.6},
        physical = false,
        pointable = true,
        selectionbox = {-0.8, -0.8, -0.8, 0.8, 0.8, 0.8},
        static_save = false,
    },
    _hp = FLAK_HP,

    _setup = function(self, owner, team)
        self._owner, self._team = owner, team
        local d = teams.DEF[team] or teams.DEF.red
        local tex = "doggiowars_basalt.png^[colorize:" .. d.tint .. ":110"
        self.object:set_properties({
            textures = {tex, tex, tex, tex, tex, tex},
            nametag = S("FLAK"), nametag_color = d.color,
        })
    end,

    _dw_on_bullet = function(self, shooter)
        if shooter and teams.of(shooter) == self._team then return false end
        self._hp = self._hp - 1
        absorbed(self._owner, "flak")
        if self._hp <= 0 then
            local pos = self.object:get_pos()
            if pos then doggiowars.explode_voxels(pos, 2, "metal") end
            self.object:remove()
        end
        return true
    end,

    on_step = function(self, dtime)
        -- věž střílí za majitele; když odešel, věž zmizí (zásah by se
        -- neměl komu připsat a palba do vlastních by nešla poznat)
        if not self._owner or not minetest.get_player_by_name(self._owner) then
            self.object:remove()
            return
        end
        self._cd = (self._cd or 0) - dtime
        if self._cd > 0 then return end
        self._cd = FLAK_PERIOD
        local pos = self.object:get_pos()
        local best, bestd
        for _, obj in ipairs(minetest.get_objects_inside_radius(pos, FLAK_RANGE)) do
            local ent = obj:get_luaentity()
            if ent and ent.name == "doggiowars:fighter" and not ent.is_dead
                    and teams.of(ent.pilot_name) ~= self._team then
                local tp = obj:get_pos()
                local d = vector.distance(pos, tp)
                if (not bestd or d < bestd)
                        and minetest.line_of_sight(pos, tp) then
                    best, bestd = obj, d
                end
            end
        end
        if not best then return end
        -- předstih: kam cíl doletí, než k němu dorazí kulka
        local tp = best:get_pos()
        local tv = best:get_velocity() or {x = 0, y = 0, z = 0}
        local aim = vector.add(tp, vector.multiply(tv, bestd / 120))
        local dir = vector.normalize(vector.subtract(aim, pos))
        doggiowars.fire_bullet(vector.add(pos, vector.multiply(dir, 1.5)),
            dir, self._owner)
        minetest.sound_play("dw_shot", {pos = pos, gain = 0.4, pitch = 0.8,
            max_hear_distance = 120}, true)
    end,
})

---------------------------------------------------------------------------
-- Stavění z ponorky
---------------------------------------------------------------------------

local kind_of = {}      -- jméno → co staví
local last_build = {}
local place_was = {}

local function target_pos(player, f)
    local eye = f.object:get_pos()
    local dir = player:get_look_dir()
    local from = vector.add(eye, vector.multiply(dir, 3))
    local to = vector.add(eye, vector.multiply(dir, BUILD_RANGE))
    for pointed in minetest.raycast(from, to, false, false) do
        if pointed.type == "node" then
            return pointed.above, true
        end
    end
    -- nic v cestě: postavit ve vzduchu 8 m před ponorkou
    return vector.round(vector.add(eye, vector.multiply(dir, 8))), false
end

-- ctf.lua: zákaz stavění u vlajky apod. → false, důvod
fortify.build_checks = {}

function fortify.build(player)
    local name = player:get_player_name()
    local f = doggiowars.get_player_fighter(player)
    if not f then return end
    if doggiowars.get_mode(name) ~= "sub" then return end
    local now = minetest.get_us_time() / 1e6
    if last_build[name] and now - last_build[name] < BUILD_COOLDOWN then return end
    last_build[name] = now

    local team = teams.of(name) or "red"
    local kind = kind_of[name] or "plate"
    local k = fortify.KINDS[kind]
    local pos = target_pos(player, f)
    pos = vector.round(pos)
    for _, chk in ipairs(fortify.build_checks) do
        local ok, why = chk(name, pos, kind)
        if not ok then hud.flash(player, why, 0xFF6A50) return end
    end
    if (scrap[team] or 0) < k.cost then
        hud.flash(player, S("Not enough scrap (@1 needed)", k.cost), 0xFF6A50)
        return
    end
    -- ne do sebe ani do spoluhráče
    for _, obj in ipairs(minetest.get_objects_inside_radius(pos, 2.5)) do
        local ent = obj:get_luaentity()
        if ent and ent.name == "doggiowars:fighter" then return end
    end

    if kind == "plate" or kind == "shield" then
        local node = minetest.get_node_or_nil(pos)
        local ndef = node and minetest.registered_nodes[node.name]
        if not ndef or not ndef.buildable_to then
            return
        end
        if kind == "shield" and shield_count(team) >= 1 then
            hud.flash(player, S("Your team already has a shield"), 0xFF6A50)
            return
        end
        -- generátor musí mít nad sebou volné nebe — zakopaný v chráněné
        -- skále by byl nezničitelný
        if kind == "shield" and not minetest.line_of_sight(
                vector.add(pos, {x = 0, y = 1, z = 0}),
                vector.add(pos, {x = 0, y = 40, z = 0})) then
            hud.flash(player, S("The shield needs open sky above it"), 0xFF6A50)
            return
        end
        minetest.set_node(pos, {name = "doggiowars:" ..
            (kind == "plate" and "armor_plate_" or "shield_gen_") .. team})
        local meta = minetest.get_meta(pos)
        meta:set_string("owner", name)
        meta:set_string("team", team)
        meta:set_int("hp", kind == "plate" and PLATE_HP or SHIELD_HP)
        if kind == "shield" then shield_register(pos, team) end
        minetest.sound_play("dw_impact_stone", {pos = pos, gain = 0.4,
            pitch = 1.4, max_hear_distance = 60}, true)
    else
        local obj = minetest.add_entity(pos, "doggiowars:" .. kind)
        local ent = obj and obj:get_luaentity()
        if not ent then return end
        ent:_setup(name, team)
    end
    add_scrap(team, -k.cost)
end

local function build_formspec(name)
    local fs = {"formspec_version[4]size[8,5.2]",
        "label[0.4,0.5;" .. minetest.formspec_escape(
            S("Build from the submarine (place button)")) .. "]"}
    for i, kind in ipairs(fortify.ORDER) do
        local k = fortify.KINDS[kind]
        local col = (i - 1) % 2
        local row = math.floor((i - 1) / 2)
        local mark = (kind_of[name] or "plate") == kind and "> " or ""
        fs[#fs + 1] = string.format("button_exit[%.1f,%.1f;3.5,1.4;b_%s;%s]",
            0.4 + col * 3.8, 1.0 + row * 1.9, kind, minetest.formspec_escape(
                mark .. k.label .. " (" .. k.cost .. ")"))
    end
    return table.concat(fs)
end

minetest.register_on_player_receive_fields(function(player, formname, fields)
    if formname ~= "doggiowars:build" then return end
    for kind in pairs(fortify.KINDS) do
        if fields["b_" .. kind] then
            kind_of[player:get_player_name()] = kind
            hud.flash(player, fortify.KINDS[kind].label, 0x5ECBFF)
        end
    end
    return true
end)

minetest.register_chatcommand("build", {
    description = S("Choose what the submarine builds: plate, mine, flak, shield"),
    params = "[plate|mine|flak|shield]",
    func = function(name, param)
        param = (param or ""):lower():gsub("%s+", "")
        if param == "" then
            minetest.show_formspec(name, "doggiowars:build", build_formspec(name))
            return true
        end
        if not fortify.KINDS[param] then
            return false, S("Options: plate, mine, flak, shield")
        end
        kind_of[name] = param
        local team = teams.of(name) or "red"
        return true, S("Building: @1. Team scrap: @2.",
            fortify.KINDS[param].label, scrap[team] or 0)
    end,
})

-- tlačítko "pokládat" v ponorce (hrana stisku)
minetest.register_globalstep(function()
    for _, p in ipairs(minetest.get_connected_players()) do
        local name = p:get_player_name()
        local place = p:get_player_control().place
        if place and not place_was[name] then
            fortify.build(p)
        end
        place_was[name] = place
    end
end)

---------------------------------------------------------------------------
-- Šrot: přírůstek časem, za sestřely; HUD v ponorce
---------------------------------------------------------------------------

table.insert(doggiowars.kill_hooks, function(victim, killer)
    if killer then add_scrap(teams.of(killer), SCRAP_KILL) end
end)

local regen_acc, hud_acc = 0, 0
local hud_on = {}
minetest.register_globalstep(function(dtime)
    regen_acc = regen_acc + dtime
    if regen_acc >= SCRAP_REGEN then
        regen_acc = 0
        add_scrap("red", 1)
        add_scrap("blue", 1)
    end
    hud_acc = hud_acc + dtime
    if hud_acc < 0.5 then return end
    hud_acc = 0
    for _, p in ipairs(minetest.get_connected_players()) do
        local name = p:get_player_name()
        local text = ""
        if doggiowars.get_mode(name) == "sub" and doggiowars.get_player_fighter(p) then
            local team = teams.of(name) or "red"
            local k = fortify.KINDS[kind_of[name] or "plate"]
            text = S("SCRAP @1   build: @2 (@3)", scrap[team] or 0, k.label, k.cost)
        end
        if not hud_on[name] then
            hud.add(p, "scrap", {
                type = "text", position = {x = 0.98, y = 0.93},
                alignment = {x = -1, y = 0}, number = 0x5ECBFF,
                size = {x = 1, y = 0}, text = text, z_index = 50,
            })
            hud_on[name] = true
        else
            hud.set(p, "scrap", {text = text})
        end
    end
end)

minetest.register_on_leaveplayer(function(player)
    local name = player:get_player_name()
    kind_of[name], last_build[name], place_was[name], hud_on[name] = nil, nil, nil, nil
end)
