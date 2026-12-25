-- Feature 8 (22 Dec 2026): the AI assistant for tutors — the database side of the ai-assistant edge function.
\set QUIET on
\pset format unaligned
\pset tuples_only on
\set stu   '00000000-0000-0000-0000-0000000000b1'
\set par   '00000000-0000-0000-0000-0000000000b2'
\set tut   '00000000-0000-0000-0000-0000000000c1'
\set tut2  '00000000-0000-0000-0000-0000000000c2'
\set pend  '00000000-0000-0000-0000-0000000000e4'
\set admin '00000000-0000-0000-0000-0000000000a1'

reset role;
delete from ai_assist_log;

\echo '--- AI assistant: settings after the migration'
select t_ok((select value = 'false'::jsonb from app_settings where key = 'ai_assistant_enabled'), 'the assistant starts switched off');
select t_ok((select value #>> '{}' = 'chosen' from app_settings where key = 'ai_assistant_scope')
            and (select value = '[]'::jsonb from app_settings where key = 'ai_assistant_tutors'), '…for chosen tutors only, and nobody is chosen');
select t_ok((select value #>> '{}' = 'deepseek' from app_settings where key = 'ai_assistant_provider'), 'the provider setting is DeepSeek');
select t_ok((select value = '20'::jsonb from app_settings where key = 'ai_assistant_daily_per_tutor')
            and (select value = '10'::jsonb from app_settings where key = 'ai_assistant_monthly_budget_usd'), '20 drafts a day per tutor, $10 a month in all');

\echo '--- AI assistant: only the edge function (service role) may start or finish a draft'
select t_as(:'tut'); set role authenticated;
select t_err(format($$select ai_assist_start(%L, 'plan')$$, :'tut'), 'permission denied', 'a tutor cannot call ai_assist_start from the app');
select t_err($$select ai_assist_finish(gen_random_uuid(), null, 1, 1)$$, 'permission denied', '… nor ai_assist_finish');
select t_err($$select * from ai_assist_log$$, 'permission denied', 'the log cannot be read from the app');
select t_err($$select admin_ai_assistant_usage()$$, 'Admins only', 'a tutor cannot read the dashboard''s usage');
select t_ok(ai_assistant_info()->>'enabled' = 'false' and ai_assistant_info()->>'reason' = 'off', 'off: the tutor''s app hides the assistant');
reset role;
select t_as(:'stu'); set role anon;
select t_err($$select ai_assistant_info()$$, 'permission denied', 'a visitor without an account cannot ask');
reset role;

select t_service(); set role service_role;
select t_ok(ai_assist_start(:'tut', 'plan')->>'error' = 'off', 'switched off: refused, nothing counted');
reset role;
update app_settings set value = 'true'::jsonb where key = 'ai_assistant_enabled';

select t_service(); set role service_role;
select t_ok(ai_assist_start(:'tut', 'plan')->>'error' = 'not_chosen', 'on, but the tutor is not on the chosen list: refused');
select t_ok(ai_assist_start(:'stu', 'plan')->>'error' = 'not_tutor', 'a student: refused');
select t_ok(ai_assist_start(:'par', 'quiz')->>'error' = 'not_tutor', 'a parent: refused');
select t_ok(ai_assist_start(:'tut', 'poem')->>'error' = 'bad_request', 'an unknown kind: refused');
reset role;
select t_ok((select count(*) = 0 from ai_assist_log), 'refusals are not counted');

select t_as(:'stu'); set role authenticated;
select t_ok(ai_assistant_info()->>'enabled' = 'false' and ai_assistant_info()->>'reason' = 'not_tutor', 'a student''s app never shows the assistant');
reset role;

-- choose the tutor in the dashboard
update app_settings set value = jsonb_build_array(:'tut'::text, :'pend'::text) where key = 'ai_assistant_tutors';
select t_as(:'tut'); set role authenticated;
select t_ok(ai_assistant_info()->>'enabled' = 'true' and (ai_assistant_info()->>'tries_left')::int = 20 and (ai_assistant_info()->>'daily')::int = 20
            and ai_assistant_info()->>'paused' = 'false' and ai_assistant_info()->>'provider' = 'deepseek', 'a chosen tutor: on, 20 drafts left today, not paused, provider named');
reset role;
select t_as(:'tut2'); set role authenticated;
select t_ok(ai_assistant_info()->>'reason' = 'not_chosen', 'another tutor who is not chosen: still hidden');
reset role;

select t_service(); set role service_role;
select ai_assist_start(:'tut', 'quiz') as s1 \gset
reset role;
select t_ok((:'s1'::jsonb) ? 'log_id' and (:'s1'::jsonb)->>'provider' = 'deepseek' and (:'s1'::jsonb)->>'model' = 'deepseek-flash'
            and ((:'s1'::jsonb)->>'max_tokens')::int = 8000, 'a chosen tutor starts a draft: DeepSeek, the default model');
select t_ok((:'s1'::jsonb)->'names'->>'tutor' = 'Samer Al-Halabi' and (:'s1'::jsonb)->'names'->'students' ? 'Layan',
  'the names of the tutor and the tutor''s students come back (only to take them out of the text)');
select t_ok(((:'s1'::jsonb)->>'tries_left')::int = 19, 'one draft used, 19 left today');
select t_ok((select tutor_id = :'tut' and kind = 'quiz' and ok is null and cost_usd = 0 from ai_assist_log where id = ((:'s1'::jsonb)->>'log_id')::uuid),
  'the draft is logged with its kind (no text kept)');
select t_ok(round(ai_assist_month_spent(), 4) = round(ai_assist_reserve_usd(), 4) and round(ai_assist_reserve_usd(), 4) = 0.0108,
  'a running draft holds its highest cost ($0.0108 at the default prices) against the budget');

select t_service(); set role service_role;
select ai_assist_finish(((:'s1'::jsonb)->>'log_id')::uuid, null, 1000, 2000);
select ai_assist_finish(((:'s1'::jsonb)->>'log_id')::uuid, 'busy', 99999, 99999);
reset role;
select t_ok((select ok and error is null and tokens_in = 1000 and tokens_out = 2000 and cost_usd = 0.00270 from ai_assist_log where id = ((:'s1'::jsonb)->>'log_id')::uuid),
  'finished: 1,000 tokens in and 2,000 out cost $0.0027, and a second answer changes nothing');
select t_ok(round(ai_assist_month_spent(), 4) = 0.0027, 'this month''s spend is the real cost now');

select t_service(); set role service_role;
select ai_assist_start(:'tut', 'explain') as s2 \gset
select ai_assist_finish(((:'s2'::jsonb)->>'log_id')::uuid, 'http_500', -5, null);
reset role;
select t_ok((select ok = false and error = 'http_500' and tokens_in = 0 and cost_usd = 0 from ai_assist_log where id = ((:'s2'::jsonb)->>'log_id')::uuid),
  'a failure is logged; odd token numbers count as 0');

select t_service(); set role service_role;
select ai_assist_start(:'tut', 'explain') as s2b \gset
select ai_assist_finish(((:'s2b'::jsonb)->>'log_id')::uuid, 'not_configured', 0, 0);
reset role;
select t_ok(not exists (select 1 from ai_assist_log where id = ((:'s2b'::jsonb)->>'log_id')::uuid),
  'no key for the provider yet: the draft is not counted at all');

\echo '--- AI assistant: provider and model settings'
update app_settings set value = '"gemini"'::jsonb where key = 'ai_assistant_provider';
select t_service(); set role service_role;
select ai_assist_start(:'tut', 'homework') as s3 \gset
reset role;
select t_ok((:'s3'::jsonb)->>'provider' = 'gemini' and (:'s3'::jsonb)->>'model' = 'gemini-3.8-flash', 'Gemini chosen: its default model');
update app_settings set value = '"gemini-9-pro"'::jsonb where key = 'ai_assistant_model';
update app_settings set value = '"openai"'::jsonb where key = 'ai_assistant_provider';
select t_service(); set role service_role;
select ai_assist_start(:'tut', 'plan') as s4 \gset
reset role;
select t_ok((:'s4'::jsonb)->>'provider' = 'deepseek' and (:'s4'::jsonb)->>'model' = 'gemini-9-pro', 'an unknown provider falls back to DeepSeek; a typed model is used as typed');
update app_settings set value = '"bad model; drop"'::jsonb where key = 'ai_assistant_model';
select t_service(); set role service_role;
select ai_assist_start(:'tut', 'plan') as s5 \gset
reset role;
select t_ok((:'s5'::jsonb)->>'model' = 'deepseek-flash', 'a model name with odd letters is ignored');
update app_settings set value = '""'::jsonb where key = 'ai_assistant_model';
update app_settings set value = '"deepseek"'::jsonb where key = 'ai_assistant_provider';
select t_service(); set role service_role;
select ai_assist_finish(((:'s3'::jsonb)->>'log_id')::uuid, null, 10, 10);
select ai_assist_finish(((:'s4'::jsonb)->>'log_id')::uuid, null, 10, 10);
select ai_assist_finish(((:'s5'::jsonb)->>'log_id')::uuid, null, 10, 10);
reset role;

\echo '--- AI assistant: the daily limit per tutor'
update app_settings set value = '"5"'::jsonb where key = 'ai_assistant_daily_per_tutor';
select t_service(); set role service_role;
select t_ok(ai_assist_start(:'tut', 'plan')->>'error' = 'daily_limit', 'five drafts in 24 hours (limit typed as text "5"): the sixth is refused');
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok((ai_assistant_info()->>'tries_left')::int = 0, 'the tutor''s panel shows 0 left today');
reset role;
-- an older draft (25 hours ago) no longer counts
update ai_assist_log set created_at = now() - interval '25 hours' where id = ((:'s1'::jsonb)->>'log_id')::uuid;
select t_service(); set role service_role;
select ai_assist_start(:'tut', 'plan') as s6 \gset
select ai_assist_finish(((:'s6'::jsonb)->>'log_id')::uuid, null, 10, 10);
reset role;
select t_ok((:'s6'::jsonb) ? 'log_id', 'a draft from 25 hours ago no longer counts against today');
update app_settings set value = '20'::jsonb where key = 'ai_assistant_daily_per_tutor';

\echo '--- AI assistant: the monthly budget'
update app_settings set value = '0.005'::jsonb where key = 'ai_assistant_monthly_budget_usd';
select t_service(); set role service_role;
select t_ok(ai_assist_start(:'tut', 'plan')->>'error' = 'budget_limit', 'spent + the highest cost of one more draft is over the budget: refused');
reset role;
select t_as(:'tut'); set role authenticated;
select t_ok(ai_assistant_info()->>'paused' = 'true' and ai_assistant_info()->>'enabled' = 'true', 'the panel says paused for this month');
reset role;
update app_settings set value = '0'::jsonb where key = 'ai_assistant_monthly_budget_usd';
select t_service(); set role service_role;
select t_ok(ai_assist_start(:'tut', 'plan')->>'error' = 'budget_limit', 'a budget of 0 stops it');
reset role;
update app_settings set value = '1'::jsonb where key = 'ai_assistant_monthly_budget_usd';
-- last month's drafts don't count
update ai_assist_log set cost_usd = 5 where id = ((:'s2'::jsonb)->>'log_id')::uuid;
update ai_assist_log set created_at = ai_assist_month_start() - interval '1 day' where id = ((:'s2'::jsonb)->>'log_id')::uuid;
select t_ok(ai_assist_month_spent() < 1, 'a $5 draft from last month is not in this month''s spend');
-- many drafts at once can't pass the budget together: the running ones hold their highest cost
update app_settings set value = '0.04'::jsonb where key = 'ai_assistant_monthly_budget_usd';
select t_service(); set role service_role;
select (ai_assist_start(:'tut', 'plan') ? 'log_id')::int + (ai_assist_start(:'tut', 'plan') ? 'log_id')::int
     + (ai_assist_start(:'tut', 'plan') ? 'log_id')::int + (ai_assist_start(:'tut', 'plan') ? 'log_id')::int
     + (ai_assist_start(:'tut', 'plan') ? 'log_id')::int as started \gset
reset role;
select t_ok(:'started'::int = 3, 'budget $0.04: only three drafts may run at once ($0.0108 each held)');
-- a draft that never finished stops holding its cost after 5 minutes
update ai_assist_log set created_at = now() - interval '6 minutes' where ok is null;
select t_ok(ai_assist_month_spent() < 0.01, 'drafts that never finished stop counting after 5 minutes');
update app_settings set value = '10'::jsonb where key = 'ai_assistant_monthly_budget_usd';

\echo '--- AI assistant: scope "all" (approved tutors only)'
update app_settings set value = '"all"'::jsonb where key = 'ai_assistant_scope';
update app_settings set value = '[]'::jsonb where key = 'ai_assistant_tutors';
select t_as(:'tut2'); set role authenticated;
select t_ok(ai_assistant_info()->>'enabled' = 'true', 'scope all: any approved tutor has it');
reset role;
select t_as(:'pend'); set role authenticated;
select t_ok(ai_assistant_info()->>'reason' = 'not_chosen', '…but not a tutor still waiting for approval');
reset role;
update app_settings set value = jsonb_build_array(:'pend'::text) where key = 'ai_assistant_tutors';
select t_as(:'pend'); set role authenticated;
select t_ok(ai_assistant_info()->>'enabled' = 'true', 'a pending tutor the Dars team chose by hand has it (for test accounts)');
reset role;
update profiles set status = 'blocked' where id = :'tut2';
select t_service(); set role service_role;
select t_ok(ai_assist_start(:'tut2', 'plan')->>'error' = 'not_tutor', 'a blocked tutor: refused');
reset role;
update profiles set status = 'active' where id = :'tut2';
update app_settings set value = '"chosen"'::jsonb where key = 'ai_assistant_scope';
update app_settings set value = jsonb_build_array(:'tut'::text) where key = 'ai_assistant_tutors';

\echo '--- AI assistant: the dashboard'
select t_as(:'admin'); set role authenticated;
select admin_ai_assistant_usage() as u \gset
reset role;
select t_ok(((:'u'::jsonb)->>'budget')::numeric = 10 and ((:'u'::jsonb)->>'month_requests')::int >= 7 and ((:'u'::jsonb)->>'month_failed')::int = 0,
  'the dashboard sees this month''s drafts, failures and the budget');
select t_ok(exists (select 1 from jsonb_array_elements((:'u'::jsonb)->'tutors') t
                    where t->>'tutor_id' = :'tut' and (t->>'chosen')::boolean and (t->>'requests')::int >= 7 and t->'kinds' ? 'plan'),
  'per tutor: chosen, drafts this month and of which kinds');
select t_ok(not exists (select 1 from jsonb_array_elements((:'u'::jsonb)->'tutors') t where t->>'tutor_id' = :'tut2'),
  'a tutor who neither is chosen nor used it is not listed');

-- clean up for the files that run after this one
delete from ai_assist_log;
update app_settings set value = 'false'::jsonb where key = 'ai_assistant_enabled';
update app_settings set value = '[]'::jsonb where key = 'ai_assistant_tutors';
\echo '--- AI assistant: migration runs twice'
\ir ../supabase/migrations/20261222000056_ai_assistant.sql
select t_ok((select value = 'false'::jsonb from app_settings where key = 'ai_assistant_enabled'), 'running the migration again keeps the settings');
