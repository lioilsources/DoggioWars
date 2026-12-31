# DoggioWars

## Účel
Samostatná hra pro Luanti 5.12+ (bez Minetest Game): ty jsi stíhací letoun nebo ponorka mezi plovoucími voxelovými ostrovy ve 12 biomech, střelba, akrobacie, chrtí závod se zlatým králíkem. Lua mody, žádný build. Součástí je prototyp portu pro Roblox (`roblox/`).

## Build a test
```
./play.sh [větev]                          # spustí lokální Luanti do světa „Doggio“ (hra je v games/ jako symlink)
./play-twitch.sh <twitch-kanál>            # totéž s chatbridge a Twitch chatem
luajit mods/chatbridge/tests/harness.lua   # jediné automatické testy (stav chatbridge)
```
Gate před pushem: hra se načte (`./play.sh`) bez chyb v logu. Release: zvednout `doggiowars.VERSION` a přidat záznam do `CHANGES` v `mods/dw_core/version.lua` a do `CHANGELOG.md`, pak tag `vX.Y.Z`. `release.yml` odmítne tag, který nesedí s verzí ve hře, a nahraje zip na GitHub Release i ContentDB.
Texty/zvuky se generují: `tools/gen_textures.py`, `gen_hud.py`, `gen_icon.py`, `gen_audio.py` (audio přes SPARK: `sparkctl exec doggiowars …`, viz hlavička souboru).

## Mapa
- `game.conf`, `minetest.conf`, `menu/` — metadata hry, výchozí nastavení (gamepad), obrázky menu
- `mods/dw_core/` — celé hraní: `mapgen`, `biomes`, `decorate`, `vehicle`, `tricks`, `weapons`, `monsters`, `race`, `rabbit`, `headlight`, `hud`, `map`, `music`, `sky`, `version`; pořadí načítání je v `init.lua`
- `mods/dw_nodes/` — ~70 vlastních bloků (`dw_nodes:`), aby hra nepotřebovala Minetest Game
- `mods/chatbridge/` — volitelný most na Twitch chat (spawnuje jen samo-mizející entity; `/chatoff`)
- `roblox/` — Studio prototyp (zdroj pravdy jsou `.lua`, `.rbxlx` je generovaný přes `build.sh`)
- `Prompts/01-PLAN-init.md` — historický plán fáze 1 (nepopisuje výsledek)
- `GAMEPAD.md` (česky), `README.md` (ovládání, příkazy, instalace)

## Invarianty
- Samostatnost a původní tvorba: žádné assety třetích stran ani Minetest Game; nové bloky patří do `dw_nodes:`.
- Názvy položek zůstávají `doggiowars:` (aliasy ze starých světů); složka hry se jmenuje `doggiowars_game`, id hry zůstává `doggiowars`.
- Mody dodávané hrou mají prefix `dw_` (požadavek ContentDB).
- Hra si nesmí sama dát síťový přístup: `chatbridge` potřebuje `secure.http_mods` a `chatbridge_url` v `minetest.conf` hráče.
- Svět je deterministický podle seedu; terén se v multiplayeru nesmí měnit zásahem z chatu.
- Verze ve hře, CHANGELOG a tag musí sedět (hlídá release workflow).

## Kam dál
`README.md`, `CHANGELOG.md`, `GAMEPAD.md`, `roblox/README.md`
