-- Smoke test of the Tuya Suez system script on a local Postgres (never on the real project).
-- Proves: the main screens' functions run, every row they write is a Tuya Suez row,
-- no Jaguar row is ever seen or changed, and nothing is readable without going through the functions.
\set ON_ERROR_STOP 1
\set QUIET 1
set client_min_messages = warning;
create schema t;   -- test helpers

-- ---------- old data, both companies (as the old CRM would have written it) ----------
insert into public.team_members (email, role, display_name, company) values
  ('abdallahsad35@gmail.com', 'admin', 'عبدالله', 'jaguar'),
  ('omar@ts.test', 'crm', 'عمر', 'tuya-suez'),
  ('jag@js.test', 'crm', 'موظف جاكور', 'jaguar');
insert into public.leads (id, name, phone, company, assigned_to) values
  ('11111111-0000-0000-0000-000000000001', 'عميل تويا قديم', '01000000001', 'tuya-suez', 'عمر'),
  ('22222222-0000-0000-0000-000000000001', 'عميل جاكور سري', '01000000002', 'jaguar', 'موظف جاكور');
insert into public.follow_ups (lead_id, note, company) values ('22222222-0000-0000-0000-000000000001', 'متابعة جاكور', 'jaguar');
insert into public.products (id, code, name, end_user_price, dealer_price, company) values
  ('11111111-0000-0000-0000-0000000000a1', 'TS-T1', 'مفتاح تويا', 1000, 800, 'tuya-suez'),
  ('22222222-0000-0000-0000-0000000000a1', 'JS-T1', 'منتج جاكور سري', 5000, 4000, 'jaguar');
insert into public.quotations (id, quote_number, lead_id, client_name, total, company) values
  ('22222222-0000-0000-0000-0000000000b1', 'JS-Q-900', '22222222-0000-0000-0000-000000000001', 'عميل جاكور سري', 5000, 'jaguar');
insert into public.quotation_items (quotation_id, name, qty, unit_price, company) values
  ('22222222-0000-0000-0000-0000000000b1', 'بند جاكور', 1, 5000, 'jaguar');
insert into public.inventory_items (id, name, quantity, unit_cost, company) values
  ('11111111-0000-0000-0000-0000000000c1', 'حساس تويا', 5, 100, 'tuya-suez'),
  ('22222222-0000-0000-0000-0000000000c1', 'مخزون جاكور سري', 9, 300, 'jaguar');
insert into public.installations (id, customer_name, phone, company) values
  ('11111111-0000-0000-0000-0000000000d1', 'تركيب تويا قديم', '01000000001', 'tuya-suez'),
  ('22222222-0000-0000-0000-0000000000d1', 'تركيب جاكور سري', '01000000002', 'jaguar');
insert into auth.users (email, raw_user_meta_data) values
  ('abdallahsad35@gmail.com', '{}'), ('omar@ts.test', '{"app":"tuya-suez-system"}'),
  ('new@ts.test', '{"app":"tuya-suez-system"}'), ('materials-customer@x.test', '{}');

-- a fingerprint of every Jaguar row, to compare at the end
create function t.jaguar_print() returns text language sql as $$
  select md5(concat_ws('|',
    (select string_agg(to_jsonb(t)::text, ',' order by t.id) from public.leads t where company = 'jaguar'),
    (select string_agg(to_jsonb(t)::text, ',' order by t.id) from public.follow_ups t where company = 'jaguar'),
    (select string_agg(to_jsonb(t)::text, ',' order by t.id) from public.products t where company = 'jaguar'),
    (select string_agg(to_jsonb(t)::text, ',' order by t.id) from public.quotations t where company = 'jaguar'),
    (select string_agg(to_jsonb(t)::text, ',' order by t.id) from public.quotation_items t where company = 'jaguar'),
    (select string_agg(to_jsonb(t)::text, ',' order by t.id) from public.inventory_items t where company = 'jaguar'),
    (select string_agg(to_jsonb(t)::text, ',' order by t.id) from public.installations t where company = 'jaguar'),
    (select string_agg(to_jsonb(t)::text, ',' order by t.email) from public.team_members t where company = 'jaguar')));
$$;
create table t.snap as select t.jaguar_print() as before,
  (select to_jsonb(t)::text from public.leads t where id = '11111111-0000-0000-0000-000000000001') as old_tuya_lead;


-- sign in as … (what PostgREST does for a request). p_header = the x-company header the system page sends.
create function t.login(p_email text, p_header boolean default true) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('email', p_email, 'role', 'authenticated', 'sub', gen_random_uuid())::text, false),
         set_config('request.headers', case when p_header then '{"x-company":"tuya-suez"}' else '{}' end, false);
$$;
-- must fail with this text
create function t.refused(p_sql text, p_like text) returns void language plpgsql as $$
begin
  begin execute p_sql; exception when others then
    if sqlerrm ilike '%' || p_like || '%' then return; end if;
    raise exception 'wrong refusal for [%]: %', p_sql, sqlerrm;
  end;
  raise exception 'was NOT refused: %', p_sql;
end $$;
-- run it; a refusal by a business rule (P0001) is fine here, a schema problem (missing table/column/function, broken constraint) is not
create function t.try(p_sql text) returns void language plpgsql as $$
begin
  execute p_sql;
exception when others then
  if sqlstate = 'P0001' then return; end if;
  raise exception 'SCHEMA PROBLEM in [%]: % (%)', p_sql, sqlerrm, sqlstate;
end $$;
create table t.ids (k text primary key, v text);
grant usage on schema t to authenticated, anon;
grant all on all tables in schema t to authenticated;

-- =====================================================================================
-- 1) the admin (Abdallah: a Jaguar admin who also works in Tuya Suez — the hard case)
-- =====================================================================================
select t.login('abdallahsad35@gmail.com');
set role authenticated;

do $$
declare j json; v text; v_lead text; v_q text; v_sale uuid; v_wh uuid; v_wh2 uuid; v_item uuid; v_cnt uuid; v_sup uuid; v_po uuid;
        v_inst text; v_part uuid; v_task uuid; v_imp uuid; v_bal uuid; r record;
begin
  -- who am I
  j := public.sys_me();
  assert (j ->> 'is_admin')::boolean, 'abdallah must be admin';
  assert (j -> 'companies')::text like '%tuya-suez%' and (j -> 'companies')::text not like '%aix%', 'companies: ' || (j -> 'companies')::text;
  perform public.sys_crm_me();

  -- clients: sees the old Tuya client, never the Jaguar one
  j := public.sys_crm_leads(null, null, 'all');
  assert j::text like '%عميل تويا قديم%', 'old tuya lead missing';
  assert j::text not like '%جاكور%', 'JAGUAR LEAD LEAKED';
  perform t.refused($q$select public.sys_crm_lead_get('22222222-0000-0000-0000-000000000001')$q$, 'not found');
  perform t.refused($q$select public.sys_crm_lead_save('22222222-0000-0000-0000-000000000001', '{"name":"hacked"}')$q$, 'not found');
  perform t.refused($q$select public.sys_crm_follow_up('22222222-0000-0000-0000-000000000001', 'hacked note')$q$, 'not found');
  perform t.refused($q$select public.sys_crm_quote_get('22222222-0000-0000-0000-0000000000b1')$q$, 'not found');
  perform t.refused($q$select public.sys_crm_quote_set_status('22222222-0000-0000-0000-0000000000b1', 'accepted')$q$, 'not found');
  perform t.refused($q$select public.sys_inst_get('22222222-0000-0000-0000-0000000000d1')$q$, 'not found');
  perform t.refused($q$select public.sys_inst_save('22222222-0000-0000-0000-0000000000d1', '{"status":"cancelled"}')$q$, 'not found');

  v_lead := public.sys_crm_lead_save(null, '{"name":"عميل تويا جديد","phone":"01011112222","area":"السويس","client_type":"end_customer","source":"facebook"}');
  insert into t.ids values ('lead', v_lead);
  perform public.sys_crm_lead_get(v_lead);
  perform public.sys_crm_lead_save(v_lead, '{"status":"contacted","notes":"مهتم"}');
  perform public.sys_crm_follow_up(v_lead, 'كلمته وعايز عرض', 'site_visit', current_date + 2);
  perform public.sys_crm_follow_up('11111111-0000-0000-0000-000000000001', 'متابعة من النظام الجديد');
  perform public.sys_crm_interaction(v_lead, '{"channel":"call","outcome":"interested","note":"مكالمة أولى"}');
  perform public.sys_crm_assign(array[v_lead], 'omar@ts.test');
  perform public.sys_crm_people(); perform public.sys_crm_ownership(); perform public.sys_crm_my_old_tasks(); perform public.sys_crm_tasks('all');

  -- products: Tuya list only
  j := public.sys_crm_products();
  assert j::text like '%مفتاح تويا%' and j::text not like '%جاكور%', 'JAGUAR PRODUCT LEAKED';
  j := public.sys_products_admin();
  assert j::text not like '%جاكور%', 'JAGUAR PRODUCT LEAKED (admin list)';
  v := public.sys_product_save(null, '{"code":"TS-NEW","name":"منتج تويا جديد","end_user_price":500,"dealer_price":400}');
  perform public.sys_product_save(v, '{"end_user_price":550}');
  perform t.refused($q$select public.sys_product_save('22222222-0000-0000-0000-0000000000a1', '{"end_user_price":1}')$q$, 'not found');

  -- quotation -> sent -> accepted -> sale -> payment
  j := public.sys_crm_quote_save(null, v_lead,
    json_build_object('client_name', 'عميل تويا جديد', 'client_type', 'end_customer', 'quote_date', current_date, 'valid_until', current_date + 7,
                      'install_pct', 0, 'discount_pct', 10, 'terms', 't', 'notes', null)::jsonb,
    '[{"product_id":"11111111-0000-0000-0000-0000000000a1","name":"مفتاح تويا","qty":2,"unit_price":1000,"discount_pct":0,"room":"الصالة"}]');
  v_q := j ->> 'id'; insert into t.ids values ('quote', v_q);
  assert (j ->> 'quote_number') like 'Q-%', 'quote number: ' || (j ->> 'quote_number');
  perform public.sys_crm_quote_get(v_q);
  j := public.sys_crm_quotes(null, null);
  assert j::text not like '%JS-Q-%' and j::text not like '%جاكور%', 'JAGUAR QUOTE LEAKED';
  perform public.sys_crm_quote_save(v_q, v_lead,
    json_build_object('client_name', 'عميل تويا جديد', 'client_type', 'end_customer', 'quote_date', current_date, 'valid_until', current_date + 7,
                      'install_pct', 5, 'discount_pct', 0)::jsonb,
    '[{"product_id":"11111111-0000-0000-0000-0000000000a1","name":"مفتاح تويا","qty":3,"unit_price":1000,"discount_pct":0}]');
  perform public.sys_crm_quote_discount(v_q, 'request'); perform public.sys_crm_quote_discount(v_q, 'approve');
  -- discount rule of Tuya Suez: approval only above 30% (checked as a salesman further down)
  perform public.sys_crm_quote_set_status(v_q, 'sent');
  perform public.sys_crm_quote_set_status(v_q, 'accepted');
  perform public.sys_sale_candidates();
  j := public.sys_sale_from_quote(v_q, 'من الاختبار'); v_sale := (j ->> 'id')::uuid;
  perform public.sys_sale_of_quote(v_q); perform public.sys_sale_get(v_sale); perform public.sys_sales_list(null, null);
  perform public.sys_sale_pay(v_sale, 500, 'cash', current_date, 'مقدم');

  -- stock
  v_wh  := public.sys_warehouse_save('tuya-suez', null, 'المخزن الرئيسي', 'السويس', true);
  v_wh2 := public.sys_warehouse_save('tuya-suez', null, 'مخزن العربية', null, true);
  j := public.sys_import_legacy('tuya-suez');           -- copies the old Tuya stock only
  assert not exists (select 1 from public.sys_items_list('tuya-suez', null) i where i.name like '%جاكور%'), 'JAGUAR STOCK IMPORTED';
  assert exists (select 1 from public.sys_items_list('tuya-suez', null) i where i.name = 'حساس تويا' and i.total_qty = 5), 'old tuya stock not imported';
  v_item := public.sys_item_save('tuya-suez', null, 'SW-3', 'مفتاح 3 خط', 'مفاتيح', 'قطعة', 2);
  perform public.sys_move('tuya-suez', v_item, v_wh, 'in', 10, null, 'وارد');
  perform public.sys_move('tuya-suez', v_item, v_wh, 'out', 1, null, 'صادر');
  perform public.sys_transfer('tuya-suez', v_item, v_wh, v_wh2, 2, 'تحويل');
  v_cnt := public.sys_count_start('tuya-suez', v_wh, 'جرد');
  perform public.sys_count_set(v_cnt, v_item, 6); perform public.sys_count_get(v_cnt); perform public.sys_count_post(v_cnt);
  perform public.sys_counts_list('tuya-suez'); perform public.sys_warehouses_list('tuya-suez'); perform public.sys_low_stock('tuya-suez');
  perform public.sys_moves_list('tuya-suez', null, 50); perform public.sys_stock_overview('tuya-suez');
  perform public.sys_item_cost_set(v_item, 120); perform public.sys_item_costs('tuya-suez');
  perform public.sys_sale_deliver(v_sale, (select jsonb_agg(jsonb_build_object('item_id', v_item, 'qty', 1))), v_wh);

  -- purchases
  v_sup := public.sys_supplier_save('tuya-suez', null, 'مورد النور', '0100', null);
  perform public.sys_suppliers_list('tuya-suez'); perform public.sys_purchase_refs('tuya-suez');
  j := public.sys_purchase_save(null, 'tuya-suez',
    json_build_object('supplier_name', 'مورد النور', 'purchase_date', current_date, 'invoice_ref', 'F-1', 'notes', null)::jsonb,
    '[{"name":"مفتاح 3 خط","qty":4,"unit_price":110}]');
  v_po := (j ->> 'id')::uuid;
  perform public.sys_purchase_get(v_po); perform public.sys_purchases_list('tuya-suez', null, null);
  perform public.sys_purchase_receive(v_po, v_wh); perform public.sys_purchase_pay(v_po, 100, 'دفعة');
  perform public.sys_purchase_docs(v_po);

  -- installations
  j := public.sys_inst_list(null, null);
  assert j::text like '%تركيب تويا قديم%' and j::text not like '%جاكور%', 'JAGUAR INSTALLATION LEAKED';
  v_inst := public.sys_inst_save(null, '{"customer_name":"تركيب تويا جديد","phone":"01011112222","area":"السويس","scheduled_date":"2026-12-10","status":"pending"}');
  insert into t.ids values ('inst', v_inst);
  perform public.sys_inst_save(v_inst, '{"status":"in_progress"}'); perform public.sys_inst_get(v_inst);
  v_part := public.sys_inst_part_take(v_inst, v_item, 1, v_wh); perform public.sys_inst_part_return(v_part);
  perform public.sys_inst_photo_add(v_inst, 'before', v_inst || '/before-1.jpg');
  perform t.refused($q$select public.sys_inst_photo_add('22222222-0000-0000-0000-0000000000d1', 'before', '22222222-0000-0000-0000-0000000000d1/before-1.jpg')$q$, 'not found');

  -- tasks
  perform public.sys_set_permission('tuya-suez', 'omar@ts.test', 'tasks', 'edit');
  v_task := public.sys_task_save(null, 'tuya-suez', 'كلّم العميل', 'تفاصيل', 'omar@ts.test', now() + interval '1 day', 'normal', false);
  perform public.sys_task_get(v_task); perform public.sys_task_comment(v_task, 'تعليق');
  perform public.sys_my_tasks(null); perform public.sys_tasks_board(null); perform public.sys_tasks_overview(); perform public.sys_task_people('tuya-suez');

  -- people, dashboard, activity, money, imports, notes, AI state
  perform public.sys_set_permission('tuya-suez', 'omar@ts.test', 'sales', 'edit');
  perform public.sys_apply_template('tuya-suez', 'new@ts.test', 'tech');
  perform public.sys_people(); perform public.sys_team_save('omar@ts.test', 'عمر');
  assert (select count(*) from public.sys_pending_signups()) = 0, 'pending signups must only list this system''s sign-ups: '
    || (select string_agg(email, ',') from public.sys_pending_signups());
  perform public.sys_relink_candidates();
  perform public.sys_dash(null); perform public.sys_dash('all'); perform public.sys_dashboard();
  perform public.sys_team_activity('today'); perform public.sys_team_activity('week'); perform public.sys_person_activity('omar@ts.test', 'week');
  perform public.sys_activity_list(100); perform public.sys_audit_list(100); perform public.sys_notifications_list(50); perform public.sys_notifications_read(null);
  j := public.sys_balances_get();
  v_bal := public.sys_balance_save(null, 'خزنة السويس', 1000, current_date, 'اختبار');
  perform public.sys_balance_move_add(v_bal, -200, 'بنزين'); perform public.sys_money_overview();
  perform public.sys_finance_viewer_set('omar@ts.test', true); perform public.sys_finance_viewer_set('omar@ts.test', false);
  j := public.sys_import_save(null, '{"supplier_name":"Shenzhen X","currency":"RMB","order_date":"2026-11-30","supplier_shipping":100}',
    '[{"name":"مفتاح 3 خط","qty":10,"unit_price":40}]');
  v_imp := (j ->> 'id')::uuid;
  perform public.sys_import_get(v_imp); perform public.sys_imports_list(null); perform public.sys_import_pay(v_imp, 100, 700, current_date, 'دفعة');
  perform public.sys_decisions_list(); perform public.sys_price_settings_get(); perform public.sys_price_settings_set(true, null);
  perform public.sys_note_save('ملحوظة', 'نص'); perform public.sys_notes_list(true);
  perform public.sys_ai_targets(); perform public.sys_ai_usage();
  perform public.sys_push_subscribe('https://fcm.googleapis.com/fcm/send/abc', 'p256', 'auth');
  insert into t.ids values ('sale', v_sale::text), ('imp', v_imp::text), ('wh', v_wh::text);
  assert coalesce(public.sys_push_public_key(), '') = '', 'VAPID key must start empty';
end $$;

-- the rest of the buttons (cancel / return / relink / approve / AI) on the same data
do $$
declare j json; v uuid; v_wh uuid; v_item uuid; v_sale uuid; v_po uuid; v_imp uuid; v_task uuid; v_photo text; v_ct uuid; v_job uuid;
begin
  select w.id into v_wh from public.sys_warehouses_list('tuya-suez') w where w.name = 'المخزن الرئيسي';
  select i.id into v_item from public.sys_items_list('tuya-suez', null) i where i.name = 'مفتاح 3 خط';
  -- task: status, proof, approve
  v_task := public.sys_task_save(null, 'tuya-suez', 'مهمة تانية', null, 'omar@ts.test', now() + interval '2 hours', 'high', true);
  perform public.sys_task_set_status(v_task, 'doing'); perform public.sys_task_set_proof(v_task, 'data:image/jpeg;base64,AAAA');
  perform public.sys_task_set_status(v_task, 'done');
  perform t.try(format('select public.sys_task_approve(%L, true, %L)', v_task, 'تمام'));
  -- sale: deliver return, cancel
  select x.v::uuid into v_sale from t.ids x where x.k = 'sale';
  select (d ->> 'id')::uuid into v from json_array_elements(public.sys_sale_get(v_sale) -> 'deliveries') d limit 1;
  assert v is not null, 'no delivery to return';
  perform t.try(format('select public.sys_sale_deliver_return(%L)', v));
  perform t.try(format('select public.sys_sale_cancel(%L, %L)', v_sale, 'اختبار'));
  -- purchase: new one, cancel
  j := public.sys_purchase_save(null, 'tuya-suez', '{"supplier_name":"مورد النور","purchase_date":"2026-12-01"}', '[{"name":"كابل","qty":1,"unit_price":50}]');
  perform t.try(format('select public.sys_purchase_doc_add(%L, %L)', j ->> 'id', 'data:image/jpeg;base64,' || repeat('A', 200)));
  perform t.try(format('select public.sys_purchase_cancel(%L, %L)', j ->> 'id', 'غلط'));
  -- import: stage, receive
  select x.v::uuid into v_imp from t.ids x where x.k = 'imp';
  perform t.try(format('select public.sys_import_stage(%L, %L)', v_imp, 'shipped'));
  perform t.try(format('select public.sys_import_receive(%L, %L)', v_imp, v_wh));
  -- install photo delete; old-CRM stock take/return (old Tuya item on a Tuya installation); a Jaguar item is refused
  select (ph ->> 'id') into v_photo from json_array_elements(public.sys_inst_get((select x.v from t.ids x where x.k = 'inst')) -> 'photos') ph limit 1;
  perform public.sys_inst_photo_delete(v_photo);
  perform t.refused(format($q$select public.sys_inst_item_take(%L, '22222222-0000-0000-0000-0000000000c1', 1)$q$, (select x.v from t.ids x where x.k = 'inst')), 'item not found');
  perform t.refused($q$select public.sys_inst_item_take('22222222-0000-0000-0000-0000000000d1', '11111111-0000-0000-0000-0000000000c1', 1)$q$, 'installation not found');
  -- client task (as the AIX engine would have created it): manual close; the AIX-only engine is not here and says so
  insert into t.ids values ('ctask', gen_random_uuid()::text);
  perform public.sys_crm_tasks('all');
  perform t.refused($q$select public.sys_decide('00000000-0000-0000-0000-000000000000', 'yes')$q$, 'decision not found');
  -- people: relink a Tuya team name to a real account; a Jaguar team member cannot be relinked from here
  perform t.refused($q$select public.sys_relink('new@ts.test', 'موظف جاكور', 'jag@js.test')$q$, 'team member not found');
  perform public.sys_relink('new@ts.test', 'عمر', 'omar@ts.test');
  perform public.sys_relink('omar@ts.test', 'عمر', 'new@ts.test');
  perform public.sys_set_admin('new@ts.test', true); perform public.sys_set_admin('new@ts.test', false);
  perform public.sys_push_unsubscribe('https://fcm.googleapis.com/fcm/send/abc');
  -- AI: without a key it must say so, never crash
  perform t.refused(format($q$select public.sys_ai_capture('voice', 'money', '[{"mime":"audio/webm","data":"%s"}]')$q$, repeat('A', 200)), 'ai');
end $$;
reset role;
insert into public.sys_config (key, value) values ('gemini_api_key', 'test-key');
insert into public.sys_l_tasks (id, lead_id, type, title, assigned_to, due_at)
  values ((select x.v from t.ids x where x.k = 'ctask')::uuid, '11111111-0000-0000-0000-000000000001', 'do_visit', 'معاينة', 'omar@ts.test', now());
set role authenticated;
do $$
declare j json;
begin
  perform public.sys_crm_task_close((select x.v from t.ids x where x.k = 'ctask'), 'اتقفلت يدوي');
  perform t.try(format($q$select public.sys_ai_start('voice', 'audio/webm', %L, 'money')$q$, repeat('A', 200)));
  j := public.sys_ai_capture('voice', 'money', format('[{"mime":"audio/webm","data":"%s"}]', repeat('A', 200))::jsonb);
  perform public.sys_ai_result((j ->> 'job')::uuid);
end $$;

-- =====================================================================================
-- 2) the same admin WITHOUT the x-company header: the old company guards (migration 004) must stop the write, not mislabel it
-- =====================================================================================
select t.login('abdallahsad35@gmail.com', false);
do $$
begin
  perform public.sys_crm_leads(null, null, 'all');   -- reading still works and is still Tuya only
  perform t.refused(format($q$select public.sys_crm_quote_set_status(%L, 'rejected')$q$, (select v from t.ids where k = 'quote')), 'not allowed');
end $$;

-- =====================================================================================
-- 3) a salesman with sales=edit: only his own clients
-- =====================================================================================
select t.login('omar@ts.test');
do $$
declare j json;
begin
  j := public.sys_me(); assert not (j ->> 'is_admin')::boolean;
  j := public.sys_crm_leads(null, null, 'mine');
  assert j::text like '%عميل تويا قديم%' and j::text like '%عميل تويا جديد%', 'omar must see the leads given to him';
  assert j::text not like '%جاكور%', 'JAGUAR LEAD LEAKED to salesman';
  perform t.refused('select public.sys_products_admin()', 'not allowed');
  perform t.refused('select public.sys_money_overview()', 'not allowed');
  perform t.refused($q$select public.sys_set_admin('omar@ts.test', true)$q$, 'not allowed');
  -- Tuya Suez discount rule: 30% goes out without approval, 36% (line 20% + quote 20%) is refused until approved
  j := public.sys_crm_quote_save(null, (select x.v from t.ids x where x.k = 'lead'),
    json_build_object('client_name', 'عميل تويا جديد', 'client_type', 'end_customer', 'quote_date', current_date, 'valid_until', current_date + 7, 'install_pct', 0, 'discount_pct', 30)::jsonb,
    '[{"product_id":"11111111-0000-0000-0000-0000000000a1","name":"مفتاح تويا","qty":1,"unit_price":1000,"discount_pct":0}]');
  perform public.sys_crm_quote_set_status(j ->> 'id', 'sent');
  j := public.sys_crm_quote_save(null, (select x.v from t.ids x where x.k = 'lead'),
    json_build_object('client_name', 'عميل تويا جديد', 'client_type', 'end_customer', 'quote_date', current_date, 'valid_until', current_date + 7, 'install_pct', 0, 'discount_pct', 20)::jsonb,
    '[{"product_id":"11111111-0000-0000-0000-0000000000a1","name":"مفتاح تويا","qty":1,"unit_price":1000,"discount_pct":20}]');   -- 20% + 20% = 36%
  perform t.refused(format($q$select public.sys_crm_quote_set_status(%L, 'sent')$q$, j ->> 'id'), 'discount needs approval');
  perform public.sys_my_tasks(null); perform public.sys_dash(null); perform public.sys_notifications_list(20);
end $$;

-- =====================================================================================
-- 4) any other signed-in user of the project (a materials-store customer, a Jaguar employee) and visitors: nothing
-- =====================================================================================
select t.login('jag@js.test');
do $$
declare t text;
begin
  perform t.refused('select public.sys_crm_leads()', 'not allowed');
  perform t.refused('select public.sys_inst_list()', 'not allowed');
  assert (public.sys_dashboard()::jsonb - 'name' - 'today') = '{"is_admin":false,"finance":false,"clients":null,"quotes":null,"sales":null,"installs":null,"purchases":null,"stock":null,"tasks":null}'::jsonb,
    'an outsider got something on the dashboard';
  assert (public.sys_me() ->> 'companies') = '[]', 'an outsider has a company';
  perform t.refused($q$select public.sys_items_list('tuya-suez')$q$, 'not allowed');
  for t in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relname like 'sys\_%' and c.relkind in ('r', 'v') loop
    perform t.refused(format('select 1 from public.%I limit 1', t), 'permission denied');
  end loop;
end $$;
reset role;
set role anon;
do $$
declare t text; f record;
begin
  for t in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
            where n.nspname = 'public' and c.relname like 'sys\_%' and c.relkind in ('r', 'v') loop
    perform t.refused(format('select 1 from public.%I limit 1', t), 'permission denied');
  end loop;
end $$;
reset role;
-- no sys function is callable by a visitor
do $$
declare v text;
begin
  select string_agg(p.proname, ', ') into v from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname like 'sys\_%' and has_function_privilege('anon', p.oid, 'execute');
  assert v is null, 'callable by anon: ' || v;
end $$;

-- =====================================================================================
-- 5) what was written, and what was not
-- =====================================================================================
do $$
begin
  assert (select before from t.snap) = t.jaguar_print(), 'A JAGUAR ROW CHANGED';
  assert (select old_tuya_lead from t.snap) = (select to_jsonb(t)::text from public.leads t where id = '11111111-0000-0000-0000-000000000001'),
    'the old Tuya lead row itself was changed by a follow-up';
  assert (select company from public.leads where id::text = (select x.v from t.ids x where x.k = 'lead')) = 'tuya-suez';
  assert (select company || '/' || quote_number from public.quotations where id::text = (select x.v from t.ids x where x.k = 'quote')) like 'tuya-suez/Q-%';
  assert not exists (select 1 from public.quotation_items i join public.quotations q on q.id = i.quotation_id where i.company <> q.company);
  assert (select company from public.installations where id::text = (select x.v from t.ids x where x.k = 'inst')) = 'tuya-suez';
  assert (select company from public.products where code = 'TS-NEW') = 'tuya-suez';
  assert (select string_agg(id, ',') from public.sys_companies) = 'tuya-suez';
  assert (select string_agg(email, ',') from public.sys_admins) = 'abdallahsad35@gmail.com';
  assert (select value from public.sys_config where key = 'finance_viewers') = 'abdallahsad35@gmail.com';
  assert (select value from public.sys_config where key = 'push_url') = 'https://jaguarsmart.com/api/sys-push';
  assert (select count(*) from public.sys_config where key in ('vapid_public', 'vapid_private') and value = '') = 2, 'VAPID keys must be empty';
  assert not exists (select 1 from public.sys_audit where company is not null and company <> 'tuya-suez');
  assert not exists (select 1 from public.sys_imports where ref = 'CN-2026-11-30'), 'AIX seed invoice must not be here';
end $$;

-- the old CRM (direct API, role crm) still edits its drafts, but cannot forge a discount decision
insert into public.quotations (id, quote_number, client_name, company, discount_status)
  values ('11111111-0000-0000-0000-0000000000b9', 'Q-TEST-9', 'عرض من الـ CRM القديم', 'tuya-suez', 'pending');
select t.login('omar@ts.test');
set role authenticated;
update public.quotations set discount_status = 'approved', discount_note = 'forged', notes = 'from old crm'
 where id = '11111111-0000-0000-0000-0000000000b9';
reset role;
do $$
declare q public.quotations;
begin
  select * into q from public.quotations where id = '11111111-0000-0000-0000-0000000000b9';
  assert q.notes = 'from old crm', 'the old CRM must still be able to edit its own draft';
  assert q.discount_status = 'pending' and q.discount_note is null, 'the old CRM path forged a discount decision';
end $$;
\echo SMOKE TEST PASSED
