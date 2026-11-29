#!/bin/sh
# Spustí DoggioWars jako server pro víc hráčů (LAN i internet).
#
#   ./host.sh                 # server na portu 30000, svět "DoggioServer"
#   ANNOUNCE=1 ./host.sh      # navíc do veřejného seznamu serverů Luanti
#   CTF=1 ./host.sh           # CTF se spustí samo od MIN_PLAYERS hráčů
#
# Ostatní se připojí v Luanti → Join Game → adresa, kterou skript vypíše,
# a port. Hru instalovat nemusí, server jim ji pošle sám.
#
# Z internetu: na routeru přesměruj UDP port (výchozí 30000) na tenhle
# počítač, nebo použij VPN typu Tailscale/ZeroTier (bez routeru). Viz
# MULTIPLAYER.md.
#
# Proměnné: WORLD, PORT, NAME (jméno serveru), MOTD, MAX_USERS, ANNOUNCE,
#           CTF, MIN_PLAYERS, ADMIN (jméno hráče s právy serveru),
#           ACTIVE_RANGE (dosah simulace v blocích, výchozí 8),
#           STATS_URL / STATS_KEY / STATS_SECRET / DISCORD_WEBHOOK (volitelně, viz
#           mods/dw_stats/README.md — klíče nikdy do gitu)
#
# Čisté POSIX sh — stejný skript spouští i docker-compose.yml (Alpine bez bashe).
set -eu

LUANTI="${LUANTI:-}"
if [ -z "$LUANTI" ]; then
  for c in /Applications/luanti.app/Contents/MacOS/luanti \
           "$HOME/Applications/luanti.app/Contents/MacOS/luanti" \
           "$(command -v luantiserver 2>/dev/null || true)" \
           "$(command -v luanti 2>/dev/null || true)"; do
    [ -n "$c" ] && [ -x "$c" ] && LUANTI="$c" && break
  done
fi
[ -x "$LUANTI" ] || { echo "Luanti nenalezen (nastav LUANTI=...)" >&2; exit 1; }

REPO="$(cd "$(dirname "$0")" && pwd)"
WORLD="${WORLD:-DoggioServer}"
PORT="${PORT:-30000}"
NAME="${NAME:-DoggioWars}"
MOTD="${MOTD:-Aerial dogfight over floating islands. /q quick messages, /who, /fly <teammate>, /ctf rules}"
MAX_USERS="${MAX_USERS:-16}"
ANNOUNCE="${ANNOUNCE:-0}"
CTF="${CTF:-0}"
MIN_PLAYERS="${MIN_PLAYERS:-4}"
ADMIN="${ADMIN:-}"
# Kolik bloků (16 m) kolem hráče server simuluje. Hra má 20 kvůli monstrům
# v dálce — pro server s víc hráči je to moc (slabé CPU laguje).
ACTIVE_RANGE="${ACTIVE_RANGE:-8}"

case "$(uname)" in
  Darwin) WORLDS="${WORLDS:-$HOME/Library/Application Support/minetest/worlds}" ;;
  *)      WORLDS="${WORLDS:-$HOME/.minetest/worlds}" ;;
esac
W="$WORLDS/$WORLD"

if [ ! -d "$W" ]; then
  echo "zakládám svět serveru: $W"
  mkdir -p "$W"
  cat > "$W/world.mt" <<EOT
gameid = doggiowars
world_name = $WORLD
backend = sqlite3
player_backend = sqlite3
auth_backend = sqlite3
mod_storage_backend = sqlite3
EOT
fi

# Nastavení serveru se generuje při každém startu — změna proměnné stačí.
CONF="$W/server.conf"
bool() { [ "$1" = "1" ] && echo true || echo false; }
cat > "$CONF" <<EOT
# Vygenerováno skriptem host.sh — needitovat, změny se přepíšou.
server_name = $NAME
server_description = $MOTD
motd = $MOTD
port = $PORT
max_users = $MAX_USERS
server_announce = $(bool "$ANNOUNCE")
server_url = https://content.luanti.org/packages/lioilsources/doggiowars_game/
default_game = doggiowars
enable_damage = true
creative_mode = false
dedicated_server_step = 0.05
active_block_range = $ACTIVE_RANGE
active_object_send_range_blocks = $ACTIVE_RANGE
# Bez hesla by si kdokoli z internetu zabral jakékoli jméno (i admina).
disallow_empty_password = true
dw_ctf_autostart = $(bool "$CTF")
dw_ctf_min_players = $MIN_PLAYERS
EOT
[ -n "$ADMIN" ] && echo "name = $ADMIN" >> "$CONF"
if [ -n "${STATS_URL:-}${DISCORD_WEBHOOK:-}" ]; then
  echo "secure.http_mods = dw_stats" >> "$CONF"
  [ -n "${STATS_URL:-}" ] && echo "dw_stats_url = $STATS_URL" >> "$CONF"
  [ -n "${STATS_KEY:-}" ] && echo "dw_stats_key = $STATS_KEY" >> "$CONF"
  [ -n "${STATS_SECRET:-}" ] && echo "dw_stats_secret = $STATS_SECRET" >> "$CONF"
  [ -n "${DISCORD_WEBHOOK:-}" ] && echo "dw_discord_webhook = $DISCORD_WEBHOOK" >> "$CONF"
  chmod 600 "$CONF"
fi

echo "DoggioWars server: svět $WORLD, port UDP $PORT, větev $(git -C "$REPO" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?')"
echo "Připojení (Luanti → Join Game; nový hráč si zvolí jméno a heslo):"
if [ -n "${IN_DOCKER:-}" ]; then
  echo "   adresa hostitele (např. joda přes Tailscale)  port ${HOST_PORT:-$PORT}"
elif command -v ipconfig >/dev/null 2>&1 && [ "$(uname)" = Darwin ]; then
  for i in en0 en1 en2; do ip=$(ipconfig getifaddr $i 2>/dev/null || true); [ -n "$ip" ] && echo "   $ip  port $PORT"; done
else
  hostname -I 2>/dev/null | tr ' ' '\n' | grep -v '^$' | sed "s/^/   /; s/\$/  port $PORT/" || true
fi
[ "$ANNOUNCE" = "1" ] && echo "Server se ohlásí do veřejného seznamu (Join Game → Public servers)."
[ "$CTF" = "1" ] && echo "CTF se spustí samo od $MIN_PLAYERS hráčů; ručně: /ctf start"
echo "Ukončení: Ctrl+C"
# luantiserver (Linux, Docker) je jen server a --server nezná; luanti (Mac) ho potřebuje.
case "$LUANTI" in
  *server) SERVER_FLAG= ;;
  *)       SERVER_FLAG=--server ;;
esac
exec "$LUANTI" $SERVER_FLAG --world "$W" --gameid doggiowars --config "$CONF" --port "$PORT"
