# dw_stats

Optional reporting for an always-on DoggioWars server: Capture the Flag
results and the list of online pilots go to Supabase (leaderboard, a web
page showing who is flying), short messages go to a Discord channel.

It does nothing unless the server admin configures it. Players never need
it. Setup (Czech) is in [MULTIPLAYER.md](../../MULTIPLAYER.md); the
database schema is `tools/supabase/schema.sql`.

Writes go through two Postgres functions that check a shared secret, so
the Supabase anon key (which is public by design) is not enough to write.
Keep the secret and the Discord webhook out of git — `host.sh` writes them
into the server's own config from environment variables.
