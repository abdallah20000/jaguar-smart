-- Smoke test of tuya_suez_127_128.sql («جدولي» + «حوّل لـ»). Runs after smoke.sql on the same database (uses its helpers and rows).
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;

-- Jaguar rows that WOULD be on the calendar if anything leaked: a follow-up today, an installation today, a sent quotation
update public.leads set next_follow_up = current_date where id = '22222222-0000-0000-0000-000000000001';
update public.installations set scheduled_date = current_date, technician = 'فني جاكور' where id = '22222222-0000-0000-0000-0000000000d1';
update public.quotations set status = 'sent', valid_until = current_date + 1 where id = '22222222-0000-0000-0000-0000000000b1';
-- and the Tuya Suez ones that must be there
update public.leads set next_follow_up = current_date where id = '11111111-0000-0000-0000-000000000001';
update public.installations set scheduled_date = current_date, scheduled_time = '10:30' where id = '11111111-0000-0000-0000-0000000000d1';
insert into public.sys_l_tasks (id, lead_id, type, title, assigned_to, due_at)
  values ('11111111-0000-0000-0000-0000000000e1', '11111111-0000-0000-0000-000000000001', 'first_call', 'كلّم عميل تويا', 'omar@ts.test', now());
create table t.snap2 as select t.jaguar_print() as before;
grant select on t.snap2 to authenticated;

select t.login('abdallahsad35@gmail.com');
set role authenticated;
do $$
declare j json; v_task uuid;
begin
  -- the list («المطلوب مننا») and the calendar range
  j := public.sys_my_agenda(null, null, null);
  assert j::text like '%تويا%', 'tuya items missing from the agenda: ' || left(j::text, 300);
  assert j::text not like '%جاكور%', 'JAGUAR ROW ON THE AGENDA';
  j := public.sys_my_agenda(null, current_date - 7, current_date + 30);
  assert j::text like '%تركيب تويا قديم%' and j::text like '%كلّم عميل تويا%', 'calendar misses tuya rows: ' || left(j::text, 300);
  assert j::text not like '%جاكور%', 'JAGUAR ROW ON THE CALENDAR';
  perform public.sys_my_agenda('omar@ts.test', current_date, current_date + 6);
  perform t.refused('select public.sys_my_agenda(null, current_date, current_date + 400)', '');   -- range is capped

  -- a date for things that have none of their own
  perform t.try(format('select public.sys_agenda_set(%L, %L, current_date + 2, %L)', 'sale_deliver', (select x.v from t.ids x where x.k = 'sale'), '14:00'));
  perform t.try(format('select public.sys_agenda_set(%L, %L, current_date + 3, null)', 'import_stage', (select x.v from t.ids x where x.k = 'imp')));
  perform t.try(format('select public.sys_agenda_set(%L, %L, null, null)', 'import_stage', (select x.v from t.ids x where x.k = 'imp')));
  perform t.refused($q$select public.sys_agenda_set('sale_collect', '00000000-0000-0000-0000-000000000000', current_date, null)$q$, 'not allowed');

  -- «حوّل لـ»: Tuya rows move, Jaguar rows are skipped untouched
  v_task := public.sys_task_save(null, 'tuya-suez', 'مهمة للتحويل', null, 'abdallahsad35@gmail.com', now() + interval '1 day', 'normal', false);
  j := public.sys_agenda_assign(jsonb_build_array(
        jsonb_build_object('k', 'task', 'id', v_task),
        jsonb_build_object('k', 'followup', 'id', '11111111-0000-0000-0000-000000000001'),
        jsonb_build_object('k', 'crm', 'id', '11111111-0000-0000-0000-0000000000e1'),
        jsonb_build_object('k', 'install', 'id', '11111111-0000-0000-0000-0000000000d1'),
        jsonb_build_object('k', 'followup', 'id', '22222222-0000-0000-0000-000000000001'),
        jsonb_build_object('k', 'quote', 'id', '22222222-0000-0000-0000-0000000000b1'),
        jsonb_build_object('k', 'install', 'id', '22222222-0000-0000-0000-0000000000d1')), 'omar@ts.test');
  assert (j ->> 'done')::int = 4, 'expected 4 moved: ' || j::text;
  assert json_array_length(j -> 'skipped') = 3 and (j -> 'skipped')::text like '%22222222%' and (j -> 'skipped')::text not like '%11111111%', 'expected the 3 Jaguar items skipped: ' || j::text;
  perform t.refused($q$select public.sys_agenda_assign('[{"k":"task","id":"x"}]', 'nobody@nowhere.test')$q$, 'person not found');
end $$;

-- a salesman (sales = edit): his own agenda only, and he cannot hand clients over
select t.login('omar@ts.test');
do $$
declare j json;
begin
  j := public.sys_my_agenda(null, current_date - 1, current_date + 7);
  assert j::text like '%كلّم عميل تويا%' and j::text not like '%جاكور%', 'salesman calendar: ' || left(j::text, 600);
  perform t.refused($q$select public.sys_agenda_assign('[{"k":"followup","id":"11111111-0000-0000-0000-000000000001"}]', 'abdallahsad35@gmail.com')$q$, 'not allowed');
end $$;

-- anybody else in the project
select t.login('jag@js.test');
do $$
declare j json;
begin
  j := public.sys_my_agenda(null, current_date - 7, current_date + 30);
  assert j::text not like '%تويا%' and j::text not like '%جاكور%', 'an outsider sees agenda rows: ' || left(j::text, 300);
  perform t.refused($q$select public.sys_agenda_assign('[{"k":"followup","id":"11111111-0000-0000-0000-000000000001"}]', 'jag@js.test')$q$, 'not allowed');
  perform t.refused('select 1 from public.sys_agenda_dates limit 1', 'permission denied');
end $$;
reset role;

do $$
declare v text;
begin
  assert (select before from t.snap2) = t.jaguar_print(), 'A JAGUAR ROW CHANGED';
  assert (select assigned_to from public.leads where id = '11111111-0000-0000-0000-000000000001') = 'omar@ts.test';
  assert (select technician from public.installations where id = '11111111-0000-0000-0000-0000000000d1') = 'omar@ts.test';
  assert (select assigned_to from public.sys_l_tasks where id = '11111111-0000-0000-0000-0000000000e1') = 'omar@ts.test';
  assert (select count(*) from public.sys_notifications where kind = 'agenda.assign' and email = 'omar@ts.test') = 1, 'the new owner was not notified';
  assert not exists (select 1 from public.sys_audit where action like 'agenda.%' and company <> 'tuya-suez');
  assert to_regprocedure('public.sys_my_agenda(text)') is null, 'the 127 version of sys_my_agenda must be gone';
  select string_agg(p.proname, ', ') into v from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'sys\_%' and has_function_privilege('anon', p.oid, 'execute');
  assert v is null, 'callable by anon: ' || v;
  assert not has_table_privilege('anon', 'public.sys_agenda_dates', 'select') and not has_table_privilege('authenticated', 'public.sys_agenda_dates', 'select');
end $$;
\echo SMOKE TEST 127+128 PASSED
