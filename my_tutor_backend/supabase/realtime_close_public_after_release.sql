-- Close the public Realtime channels (tester finding 18 Dec, item 2).
--
-- NOT a migration: run it by hand in the Supabase SQL editor AFTER the new app build (the one with the 18 Dec
-- fixes) is released, then turn off "Allow public access" in Realtime settings.
--
-- What it does:
--   1. realtime_public_fallback = false: apps stop opening the public twin of each channel.
--   2. min_app_build = the new build: older apps (which still use the public twins) show "update required".
--
-- Before you run it: put the build number of the new release in the line marked  <-- RELEASE BUILD.
-- It never lowers min_app_build, and it is harmless to run twice.
do $$
declare
  release_build int := 86;   -- <-- RELEASE BUILD: the number shown on the GitHub release with the 18 Dec fixes
  cur int;
begin
  select coalesce((value #>> '{}')::int, 0) into cur from app_settings where key = 'min_app_build';
  insert into app_settings (key, value) values ('min_app_build', to_jsonb(greatest(coalesce(cur, 0), release_build)))
    on conflict (key) do update set value = excluded.value;
  insert into app_settings (key, value) values ('realtime_public_fallback', 'false'::jsonb)
    on conflict (key) do update set value = excluded.value;
end $$;

select key, value from app_settings where key in ('min_app_build', 'realtime_public_fallback') order by key;
