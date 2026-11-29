# DoggioWars pro víc hráčů

Vše běží na serveru Luanti s modem hry. Hráči hru instalovat nemusí —
server jim ji při připojení pošle sám (poprvé ~18 MB kvůli hudbě).

## 1. Stejná síť (doma, LAN)

Nejjednodušší: jeden hráč v Luanti → **Host Game**, vybere DoggioWars,
zaškrtne *Host Server*. Ostatní: **Join Game** → jeho IP adresa, port
30000.

Lepší (plynulejší let, kratší krok serveru):

```
./host.sh
```

Vypíše adresu, na kterou se ostatní připojí. Svět serveru je zvlášť
(`DoggioServer`), tvůj singleplayer svět zůstane netknutý. `ADMIN=tvojejmeno
./host.sh` ti dá práva serveru (`/ctf stop` apod.).

## 2. Přes internet zdarma

- **Tailscale / ZeroTier** (nejjednodušší, bez routeru): všichni si
  nainstalují aplikaci, připojí se do stejné sítě a hrají jako v LAN na
  adresu 100.x.y.z.
- **Přesměrování portu**: na routeru přesměruj **UDP** 30000 na počítač,
  kde běží `./host.sh`; ostatní se připojí na tvou veřejnou IP.
- **Veřejný seznam**: `ANNOUNCE=1 ./host.sh` (s přesměrovaným portem) —
  server se objeví v Join Game → veřejné servery.
- **Server, který běží pořád** (NAS, Raspberry Pi 5, bezplatná cloudová
  VM) — nejlíp v Dockeru, viz níž.
- Cloudflare Tunnel **nejde** — Luanti mluví UDP, tunel umí jen HTTP/TCP.

Každý nový hráč si při prvním připojení zvolí jméno **a heslo** (server
prázdné heslo nepustí, jinak by si kdokoli vzal tvoje admin jméno).

### Docker (stálý server)

```
git clone https://github.com/lioilsources/DoggioWars.git doggiowars
cd doggiowars && git checkout feature/coop
echo "ADMIN=tvojejmeno" > .env      # další proměnné viz docker-compose.yml
docker compose up -d
```

Oficiální obraz Luanti 5.16.1, hra se připojí přímo z gitu (jen pro
čtení), svět je ve volume `doggiowars-data`, limit paměti 2 GB, po
restartu stroje se server rozjede sám. Nová verze hry:
`git pull && docker compose restart`. Log: `docker compose logs -f`.

Ping nad ~80 ms je na stíhačce znát (řízení počítá server). Hrajte s
lidmi ve stejném regionu.

## 3. Capture the Flag

`/ctf rules` vysvětlí pravidla, `/ctf start` spustí zápas (od 2 hráčů).
Na stálém serveru `CTF=1 MIN_PLAYERS=4 ./host.sh` — zápas se spustí sám.

- Týmy se na začátku zamíchají napůl. Vlajka každého týmu leží v trezoru
  ~18 m pod povrchem vlastního ostrova.
- **Prvních 60 s stavění**: z ponorky tlačítkem *pokládat* (pravé
  tlačítko myši / L2 / dotykové tlačítko). Co se staví: `/build`.
- Vlajku nepřítele vezmeš dotykem, doneseš na **vlastní plošinu** nad
  vlastním ostrovem (žlutá značka) — jen když je tvoje vlajka doma.
- Ponorka s vlajkou ji předá stíhačce spoluhráče prostým přiblížením.
- Nosič je pomalejší a bez boostu. Upuštěnou vlastní vlajku vrátíš
  dotykem (jinak se za 30 s vrátí sama).
- Režim (stíhačka/ponorka) jde během zápasu přepnout jen u vlastní
  základny nebo hned po respawnu.
- Každý zápas se hraje na **další dvojici ostrovů** — tunely z minula
  nevadí.

| Akce | Body |
|---|---|
| Donesení vlajky | 50 (spoluhráči do 80 m 20) |
| Sebrání vlajky z trezoru | 10 |
| Vrácení vlastní vlajky | 15 |
| Sestřel / nosiče / u vlastní vlajky | 10 / 25 / 15 |
| Zničený generátor štítu | 20 |
| Zásah pohlcený tvým opevněním | 1 (max 30) |
| Výhra týmu | osobní body × 1,5 |

### Opevnění (šrot týmu: start 40, +1 za 15 s, +3 za sestřel)

| `/build` | Cena | Co dělá |
|---|---|---|
| `plate` | 1 | pancéřový blok, 3 zásahy, kulka jím nevyvrtá tunel |
| `mine` | 5 | balon, vybuchne u rychlé nepřátelské stíhačky (ponorka propluje) |
| `flak` | 20 | věž, střílí na nepřátele do 70 m; výkrut se jí vyhne |
| `shield` | 15 | generátor: terén v okruhu 12 m nejde prostřelit; 10 zásahů, 1 na tým, musí mít nad sebou nebe |

## 4. Potkávání

- `/who` — kdo je online, v jakém týmu a u jakého ostrova
- `/fly <jméno>` — přelet ke spoluhráči (jednou za 30 s, ne během zápasu)
- `/q` — rychlé hlášky týmu (tlačítka; `/q 1`–`/q 8` napřímo); každý je
  dostane ve svém jazyce
- spoluhráči mají nad sebou značku se jménem a vzdáleností, na mapě (Z)
  jsou barevné tečky
- `/team red|blue` — přestup (mimo zápas, jen do menšího týmu)

## 5. Supabase a Discord (volitelné)

Mod `dw_stats` pošle výsledky zápasů a seznam online hráčů do Supabase a
krátké zprávy na Discord („někdo létá“, „začíná CTF“, výsledek).

1. V Supabase → SQL editor spusť `tools/supabase/schema.sql`.
2. Přečti si vygenerované tajemství:
   `select value from private.config where key = 'stats_secret';`
3. Discord: kanál → Upravit → Integrace → Webhooky → nový → zkopírovat URL.
4. Spusť server s proměnnými (do gitu je **nikdy** nedávej):

```
STATS_URL=https://<projekt>.supabase.co STATS_KEY=<anon key> \
STATS_SECRET=<tajemství> DISCORD_WEBHOOK=<url> ./host.sh
```

Žebříček: view `leaderboard`, stav serveru: tabulka `server_status` —
obojí čitelné anon klíčem, takže jde rovnou zobrazit na webu.

## Nastavení serveru

| Nastavení | Výchozí | |
|---|---|---|
| `dw_friendly_fire` | `off` | spoluhráči se navzájem nezraní |
| `dw_ctf_autostart` | `false` | CTF se spustí samo (host.sh: `CTF=1`) |
| `dw_ctf_min_players` | `4` | kolik hráčů potřebuje automatický start |
| `active_block_range` | `8` (Docker `6`) | dosah simulace kolem hráče v blocích; host.sh/compose: `ACTIVE_RANGE`. Hra sama má 20 — na slabém CPU laguje |
