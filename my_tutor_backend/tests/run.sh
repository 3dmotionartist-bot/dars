#!/usr/bin/env bash
# Recreates a scratch database, loads the Supabase stub + migrations + seed, runs the scenario test.
set -euo pipefail
PERF=0; [ "${1:-}" = "--perf" ] && PERF=1
DB=${DB:-dars_test}
HERE="$(cd "$(dirname "$0")/.." && pwd)"
dropdb --if-exists "$DB" && createdb "$DB"
psql -q -v ON_ERROR_STOP=1 -d "$DB" -c "do \$\$ begin if not exists (select from pg_roles where rolname='anon') then
  create role anon nologin; create role authenticated nologin; create role service_role nologin bypassrls; end if; end \$\$;"
sed '/^create role/d;/^grant anon, authenticated, service_role to authenticator/d' "$HERE/tests/supabase_stub.sql" | psql -q -v ON_ERROR_STOP=1 -d "$DB"
for f in "$HERE"/supabase/migrations/*.sql "$HERE/supabase/seed.sql"; do psql -q -v ON_ERROR_STOP=1 -d "$DB" -f "$f"; done
# The older test files were written before Round F: they book tutors that never saved working hours and pay out
# earnings at once. They run with those two rules relaxed; tests/round_f.sql switches them back and tests them.
psql -q -v ON_ERROR_STOP=1 -d "$DB" -c "update app_settings set value = 'true' where key = 'bookable_without_hours'; update app_settings set value = '0' where key = 'earnings_hold_hours'; update app_settings set value = 'true' where key = 'chat_calls_anytime'; update app_settings set value = 'true' where key = 'allow_admin_booking'; update app_settings set value = '0' where key = 'deliver_after_pct'; update app_settings set value = 'false' where key = 'deliver_needs_join';"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/flows.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/week_fixes.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/retest_fixes.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/week2.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/week2_retest.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/capacity.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_b.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_d.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_e.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_f.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_h.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_g.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_g2.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_h2_crash.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_i1.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_i1b.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/round_i1c.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch2.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch3.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch3fix.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch3fix2.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/launch1c.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch6.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch7.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch9.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch8.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch10.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch11.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/ai_draft.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch4.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch5.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/review16dec.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/session1.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/session2.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/build83.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/build83_admin.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/tester18dec.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/invite_weekly.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/open_items.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/chat_broadcast.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/subjects_admin.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch20dec_a.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/batch20dec_b.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/group_lessons.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/lesson_recording.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/ai_assistant.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/build107.sql"
psql -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/tests/premium_plan.sql"
# 25 Dec: signed-out lock-down (SQL 061). The block always rolls back; every result line must be PASS.
# The tests above re-run older migrations, which grant to visitors again, so 061 runs again first (as on live, last).
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261225000061_anon_function_lockdown.sql" >/dev/null
LOCK=$(psql -d "$DB" -f "$HERE/tests/anon_lockdown.sql" 2>&1 || true)
echo "$LOCK" | grep -E "PASS|FAIL" | sed 's/^/     /'
echo "$LOCK" | grep -q "PASS 6" && ! echo "$LOCK" | grep -q "FAIL" || { echo "FAIL: signed-out lock-down tests"; exit 1; }
echo "ok   signed-out lock-down (SQL 061)"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261212000032_launch1c.sql" >/dev/null && echo "ok   launch fixes migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261214000033_batch6.sql" >/dev/null 2>&1 && echo "ok   batch 6 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261215000034_batch7.sql" >/dev/null 2>&1 && echo "ok   batch 7 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261215000035_batch9.sql" >/dev/null 2>&1 && echo "ok   batch 9 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261215000036_batch8.sql" >/dev/null 2>&1 && echo "ok   batch 8 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261215000037_batch10.sql" >/dev/null 2>&1 && echo "ok   batch 10 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261216000038_batch11.sql" >/dev/null 2>&1 && echo "ok   batch 11 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261216000039_ai_draft.sql" >/dev/null 2>&1 && echo "ok   AI draft migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261216000040_batch4.sql" >/dev/null 2>&1 && echo "ok   batch 4 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261216000041_batch5.sql" >/dev/null 2>&1 && echo "ok   batch 5 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261216000042_review16dec.sql" >/dev/null || { echo "FAIL: review 16 Dec migration does not run twice"; exit 1; }
echo "ok   review 16 Dec migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261216000043_session1.sql" >/dev/null 2>&1 || { echo "FAIL: session 1 migration does not run twice"; exit 1; }
echo "ok   session 1 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261217000044_session2.sql" >/dev/null 2>&1 || { echo "FAIL: session 2 migration does not run twice"; exit 1; }
echo "ok   session 2 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261218000045_build83.sql" >/dev/null 2>&1 || { echo "FAIL: build 83 migration does not run twice"; exit 1; }
echo "ok   build 83 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261218000046_build83_admin.sql" >/dev/null 2>&1 || { echo "FAIL: build 83 admin migration does not run twice"; exit 1; }
echo "ok   build 83 admin migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261218000047_tester18dec.sql" >/dev/null 2>&1 || { echo "FAIL: tester 18 Dec migration does not run twice"; exit 1; }
echo "ok   tester 18 Dec migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261218000048_open_items.sql" >/dev/null 2>&1 || { echo "FAIL: open items 18 Dec migration does not run twice"; exit 1; }
echo "ok   open items 18 Dec migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261219000049_chat_broadcast.sql" >/dev/null 2>&1 || { echo "FAIL: chat broadcast migration does not run twice"; exit 1; }
echo "ok   chat broadcast migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261220000050_subjects_admin.sql" >/dev/null 2>&1 || { echo "FAIL: subjects migration does not run twice"; exit 1; }
echo "ok   subjects migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261220000052_batch20dec_a.sql" >/dev/null 2>&1 || { echo "FAIL: batch 20 Dec A migration does not run twice"; exit 1; }
echo "ok   batch 20 Dec A migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261220000053_batch20dec_b.sql" >/dev/null 2>&1 || { echo "FAIL: batch 20 Dec B migration does not run twice"; exit 1; }
echo "ok   batch 20 Dec B migration runs twice without error"
# Batch 3: the migration is safe to run a second time
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261209000029_batch3.sql" >/dev/null && echo "ok   batch 3 migration runs twice without error"
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261212000031_batch3fix2.sql" >/dev/null && echo "ok   batch 3-fix2 migration runs twice without error"
# Round I1c: the migration is safe to run a second time
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261203000027_round_i1c.sql" >/dev/null && echo "ok   round I1c migration runs twice without error"
# 20 Dec: invite code + weekly parent report migration runs twice without error
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261220000051_invite_weekly.sql" >/dev/null 2>&1 || { echo "FAIL: invite + weekly report migration does not run twice"; exit 1; }
echo "ok   invite + weekly report migration runs twice without error"
# 21 Dec: group lessons migration runs twice without error
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261221000054_group_lessons.sql" >/dev/null 2>&1 || { echo "FAIL: group lessons migration does not run twice"; exit 1; }
echo "ok   group lessons migration runs twice without error"
# 21 Dec: lesson recording migration runs twice without error
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261221000055_lesson_recording.sql" >/dev/null 2>&1 || { echo "FAIL: lesson recording migration does not run twice"; exit 1; }
echo "ok   lesson recording migration runs twice without error"
# 22 Dec: AI assistant migration runs twice without error
psql -v ON_ERROR_STOP=1 -q -d "$DB" -f "$HERE/supabase/migrations/20261222000056_ai_assistant.sql" >/dev/null 2>&1 || { echo "FAIL: AI assistant migration does not run twice"; exit 1; }
echo "ok   AI assistant migration runs twice without error"
# 22 Dec: premium tutor plan migration runs twice, in one transaction like the SQL editor
psql -v ON_ERROR_STOP=1 -q -1 -d "$DB" -f "$HERE/supabase/migrations/20261222000057_premium_plan.sql" >/dev/null 2>&1 || { echo "FAIL: premium plan migration does not run twice"; exit 1; }
echo "ok   premium plan migration runs twice without error"
# 25 Dec: signed-out lock-down migration runs twice, in one transaction like the SQL editor
psql -v ON_ERROR_STOP=1 -q -1 -d "$DB" -f "$HERE/supabase/migrations/20261225000061_anon_function_lockdown.sql" >/dev/null 2>&1 || { echo "FAIL: lock-down migration does not run twice"; exit 1; }
psql -v ON_ERROR_STOP=1 -q -1 -d "$DB" -f "$HERE/supabase/migrations/20261225000062_build107_fixes.sql" >/dev/null 2>&1 || { echo "FAIL: build 107 migration does not run twice"; exit 1; }
echo "ok   lock-down migration runs twice without error"
# Edge functions turn-credentials and push-notifications (fakes for Cloudflare / Firebase / Supabase; Node 22+)
if command -v node >/dev/null 2>&1 && node -e 'process.exit(Number(process.versions.node.split(".")[0]) < 22 ? 1 : 0)'; then
  node --experimental-strip-types --no-warnings "$HERE/tests/turn_credentials.test.mjs" \
    || { echo "FAIL: turn-credentials tests"; exit 1; }
  node --experimental-strip-types --no-warnings "$HERE/tests/push_notifications.test.mjs" \
    || { echo "FAIL: push-notifications tests"; exit 1; }
  node --experimental-strip-types --no-warnings "$HERE/tests/ai_lesson_draft.test.mjs" \
    || { echo "FAIL: ai-lesson-draft tests"; exit 1; }
  node --experimental-strip-types --no-warnings "$HERE/tests/send_emails.test.mjs" \
    || { echo "FAIL: send-emails tests"; exit 1; }
  node --experimental-strip-types --no-warnings "$HERE/tests/group_call.test.mjs" \
    || { echo "FAIL: group-call tests"; exit 1; }
  node --experimental-strip-types --no-warnings "$HERE/tests/recording_cleanup.test.mjs" \
    || { echo "FAIL: recording-cleanup tests"; exit 1; }
  node --experimental-strip-types --no-warnings "$HERE/tests/ai_assistant.test.mjs" \
    || { echo "FAIL: ai-assistant tests"; exit 1; }
  node "$HERE/tests/admin_dashboard.test.mjs" || { echo "FAIL: admin dashboard tests"; exit 1; }
  node "$HERE/tests/call_page.test.mjs" || { echo "FAIL: call page tests"; exit 1; }
  node "$HERE/tests/loadtest.test.mjs" || { echo "FAIL: load test script checks"; exit 1; }
else
  echo "skip edge-function tests (Node 22+ not found)"
fi

# --perf: big copy (50,000 users, ~78,000 chats, ~1.9 M messages) and timings. Not part of the default run.
if [ "$PERF" = 1 ]; then
  P=${PERF_DB:-dars_perf}
  dropdb --if-exists "$P" && createdb "$P"
  sed '/^create role/d;/^grant anon, authenticated, service_role to authenticator/d' "$HERE/tests/supabase_stub.sql" | psql -q -v ON_ERROR_STOP=1 -d "$P"
  for f in "$HERE"/supabase/migrations/*.sql "$HERE/supabase/seed.sql"; do psql -q -v ON_ERROR_STOP=1 -d "$P" -f "$f"; done
  psql -v ON_ERROR_STOP=1 -d "$P" -f "$HERE/tests/perf_seed.sql"
  psql -v ON_ERROR_STOP=1 -d "$P" -f "$HERE/tests/perf_check.sql"
fi
