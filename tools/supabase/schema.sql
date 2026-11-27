-- DoggioWars — Supabase schema for mods/dw_stats.
-- Run once in the Supabase SQL editor. Then set the shared secret:
--
--     update private.config set value = '<long random string>' where key = 'stats_secret';
--
-- and give the same string to the server as STATS_SECRET (host.sh).
--
-- Reading is public (leaderboard, "who is flying" web page via the anon
-- key). Writing only goes through submit_match / report_status, which
-- check the secret — the anon key alone cannot write anything.

create schema if not exists private;

create table if not exists private.config (
    key   text primary key,
    value text not null
);
insert into private.config (key, value)
values ('stats_secret', replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''))
on conflict (key) do nothing;
revoke all on schema private from anon, authenticated;

create table if not exists public.matches (
    id           bigint generated always as identity primary key,
    server       text not null,
    arena        int,
    started_at   timestamptz,
    ended_at     timestamptz not null default now(),
    winner       text check (winner in ('red', 'blue')),
    caps_red     int not null default 0,
    caps_blue    int not null default 0,
    points_red   int not null default 0,
    points_blue  int not null default 0
);

create table if not exists public.match_players (
    match_id  bigint not null references public.matches(id) on delete cascade,
    name      text not null,
    team      text,
    points    int not null default 0,
    kills     int not null default 0,
    deaths    int not null default 0,
    caps      int not null default 0,
    returns   int not null default 0,
    primary key (match_id, name)
);

create table if not exists public.server_status (
    server      text primary key,
    online      int not null default 0,
    players     text[] not null default '{}',
    updated_at  timestamptz not null default now()
);

alter table public.matches       enable row level security;
alter table public.match_players enable row level security;
alter table public.server_status enable row level security;

drop policy if exists "public read" on public.matches;
drop policy if exists "public read" on public.match_players;
drop policy if exists "public read" on public.server_status;
create policy "public read" on public.matches       for select using (true);
create policy "public read" on public.match_players for select using (true);
create policy "public read" on public.server_status for select using (true);

-- Names are per server in Luanti, so the leaderboard is per server too.
create or replace view public.leaderboard
with (security_invoker = true) as
select
    m.server,
    p.name,
    count(*)                                   as matches,
    count(*) filter (where p.team = m.winner)  as wins,
    sum(p.points)                              as points,
    sum(p.kills)                               as kills,
    sum(p.deaths)                              as deaths,
    sum(p.caps)                                as caps
from public.match_players p
join public.matches m on m.id = p.match_id
group by m.server, p.name;

create or replace function private.check_secret(secret text)
returns void language plpgsql security definer set search_path = '' as $$
begin
    if secret is null or secret <> (select value from private.config where key = 'stats_secret') then
        raise exception 'bad secret' using errcode = '42501';
    end if;
end $$;

create or replace function public.submit_match(secret text, p_server text, p_match jsonb)
returns bigint language plpgsql security definer set search_path = '' as $$
declare
    mid bigint;
    pl  jsonb;
begin
    perform private.check_secret(secret);
    insert into public.matches (server, arena, started_at, ended_at, winner,
            caps_red, caps_blue, points_red, points_blue)
    values (
        left(p_server, 80),
        (p_match->>'arena')::int,
        to_timestamp((p_match->>'started')::double precision),
        to_timestamp((p_match->>'ended')::double precision),
        p_match->>'winner',
        coalesce((p_match->'caps'->>'red')::int, 0),
        coalesce((p_match->'caps'->>'blue')::int, 0),
        coalesce((p_match->'team_points'->>'red')::int, 0),
        coalesce((p_match->'team_points'->>'blue')::int, 0))
    returning id into mid;
    for pl in select * from jsonb_array_elements(coalesce(p_match->'players', '[]'::jsonb)) loop
        insert into public.match_players (match_id, name, team, points, kills,
                deaths, caps, returns)
        values (mid, left(pl->>'name', 40), pl->>'team',
            coalesce((pl->>'points')::int, 0), coalesce((pl->>'kills')::int, 0),
            coalesce((pl->>'deaths')::int, 0), coalesce((pl->>'caps')::int, 0),
            coalesce((pl->>'returns')::int, 0))
        on conflict do nothing;
    end loop;
    return mid;
end $$;

create or replace function public.report_status(secret text, p_server text,
        p_online int, p_players text[])
returns void language plpgsql security definer set search_path = '' as $$
begin
    perform private.check_secret(secret);
    insert into public.server_status (server, online, players, updated_at)
    values (left(p_server, 80), coalesce(p_online, 0),
            coalesce(p_players[1:64], '{}'), now())
    on conflict (server) do update
        set online = excluded.online, players = excluded.players,
            updated_at = now();
end $$;

revoke all on function private.check_secret(text) from public, anon, authenticated;
grant execute on function public.submit_match(text, text, jsonb) to anon;
grant execute on function public.report_status(text, text, int, text[]) to anon;
