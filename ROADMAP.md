# ROADMAP — DoggioWars

Samostatná Luanti hra (Lua): stíhačka/ponorka mezi plovoucími ostrovy, střelba, závod s králíkem, monstra a Twitch chat spawn; plus prototyp pro Roblox.

Rozdíl mezi plánem a skutečným stavem k **31. 12. 2026**, ověřeno proti hlavní větvi repa. Co z repa ověřit nejde, je označené „neověřeno“.

## Stav

- Stav: udržované (v2.5.2 na ContentDB, větve rozdělané)
- Poslední commit 2026-11-23 (main i větev coop 2026-11-29)

## Zbývá

- [ ] Co-op/server: větev `feature/coop` (compose, host.sh, ACTIVE_RANGE) není sloučená do main (`zdroj: git log origin/feature/coop`)
- [ ] `feature/fantasy-mobs` (GLB postavy z UGC factory na ostrovech) a `feature/bore-tunnels` (tunely, hudba, zvuky) rozpracované; část je už na main (neověřeno) (`zdroj: git log`)
- [ ] Roblox port: triky (barrel roll, looping, Immelmann), gamepad, multiplayer s RemoteEvents, vlastní mesh letadla, voxelový vzhled ostrovů (`zdroj: roblox/README.md „Další kroky“`)
- [ ] Monstra jsou zatím jen dekorace (nehrozí hráči) (`zdroj: README.md`)
- [ ] Automatické testy jen pro `chatbridge`; hra samotná bez testů a bez CI na PR (`zdroj: git ls-tree`)

## Údržba

Po milníku odškrtni hotové, doplň nové a oprav datum. Podrobnosti patří do plánů, tady je jen výtah.
