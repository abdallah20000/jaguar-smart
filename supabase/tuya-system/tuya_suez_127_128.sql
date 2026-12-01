-- =====================================================================================
-- Tuya Suez — «جدولي» (AIX migrations 127 + 128 متحوّلين لتويا سويس)
-- لم يُنفّذ — عبدالله يضغط Run بنفسه | NOT RUN YET.
--
-- المشروع: Supabase بتاع Jaguar / Tuya Suez  (ref: snrsfpprlynixotjipmo)
-- SQL Editor: https://supabase.com/dashboard/project/snrsfpprlynixotjipmo/sql/new
-- بيتشغّل فوق tuya_suez_system_114_126.sql (لازم يكون اتشغّل قبله). الملف متولّد من supabase/tuya-system/build.mjs.
--
-- اللي بيضيفه: جدول واحد جديد sys_agenda_dates (فاضي) + 3 دوال:
--   sys_my_agenda(p_who, p_from, p_to)   «جدولي»: الكالندر (يوم / أسبوع / شهر) وليستة «المطلوب مننا»
--   sys_agenda_set(...)                  ميعاد للتسليم / التحصيل / الاستلام / الاستيراد
--   sys_agenda_assign(p_items, p_to)     «حوّل لـ» لبند أو أكتر + إشعار push للشخص الجديد
-- نفس الفصل: الدوال بتقرا وتكتب من views sys_l_* (صفوف company = 'tuya-suez' بس) — ولا صف جاكور.
-- مفيش ALTER ولا DROP ولا UPDATE ولا DELETE لأي جدول أو صف موجود. الداتا بتتغيّر بس لما حد يدوس «حوّل لـ» من التطبيق.
-- آمن لو اتشغّل مرتين. transaction واحدة: لو أي حاجة فشلت، ولا حاجة بتتغيّر.
-- الترتيب: الـ SQL ده الأول، وبعدين دمج الـ PR (الدمج بينشر الواجهة على طول).
-- =====================================================================================

begin;

-- stop early unless the Tuya Suez system (the base script) is what is installed here
do $$
begin
  if to_regclass('public.sys_companies') is null or to_regclass('public.sys_l_leads') is null or to_regclass('public.sys_l_tasks') is null
     or to_regprocedure('public.sys_dash(text)') is null or to_regprocedure('public.sys_task_role(uuid)') is null then
    raise exception 'STOP: run tuya_suez_system_114_126.sql first — nothing was changed';
  end if;
  if exists (select 1 from public.sys_companies c where c.id <> 'tuya-suez') then
    raise exception 'STOP: public.sys_companies holds another company — nothing was changed';
  end if;
end $$;

-- #####################################################################################
-- ## from AIX migration 127_sys_agenda.sql
-- #####################################################################################
create table if not exists public.sys_agenda_dates (
  ref_kind  text not null check (ref_kind in ('sale_deliver','sale_collect','purchase_receive','import_stage')),
  ref_id    text not null,
  due_on    date not null,
  due_time  text check (due_time is null or due_time ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'),
  set_by    text,
  set_at    timestamptz not null default now(),
  primary key (ref_kind, ref_id)
);
alter table public.sys_agenda_dates enable row level security;
revoke all on public.sys_agenda_dates from anon, authenticated;

-- a date (and optional time) for an item that has none in its own table. p_date null = remove it.
create or replace function public.sys_agenda_set(p_kind text, p_id text, p_date date, p_time text default null)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me  text := public.sys_my_email();
  v_ok  boolean := false;
  v_co  text;
  v_tm  text := nullif(btrim(coalesce(p_time, '')), '');
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  if p_kind is null or p_kind not in ('sale_deliver','sale_collect','purchase_receive','import_stage') then raise exception 'bad kind'; end if;
  if v_tm is not null and v_tm !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$' then raise exception 'bad time'; end if;
  if p_kind in ('sale_deliver','sale_collect') then
    v_ok := exists (select 1 from public.sys_sales_orders o where o.id::text = p_id and o.status <> 'cancelled')
            and (public.sys_crm_level() >= 3 or (public.sys_crm_level() >= 2 and exists (
                   select 1 from public.sys_sales_orders o left join public.sys_l_leads l on l.id::text = o.lead_id
                    where o.id::text = p_id and (lower(coalesce(o.created_by, '')) = v_me
                       or public.sys_crm_owner_email(l.assigned_to::text) = v_me))));
  elsif p_kind = 'purchase_receive' then
    select p.company into v_co from public.sys_purchases p where p.id::text = p_id and p.status = 'open';
    v_ok := v_co is not null and public.sys_can(v_co, 'purchasing', 'edit');
  else
    v_ok := public.sys_import_can() and exists (select 1 from public.sys_imports i where i.id::text = p_id);
  end if;
  if not v_ok then raise exception 'not allowed'; end if;
  if p_date is null then
    delete from public.sys_agenda_dates where ref_kind = p_kind and ref_id = p_id;
  else
    if p_date < (now() at time zone 'Africa/Cairo')::date - 1 then raise exception 'date in the past'; end if;
    insert into public.sys_agenda_dates (ref_kind, ref_id, due_on, due_time, set_by) values (p_kind, p_id, p_date, v_tm, v_me)
    on conflict (ref_kind, ref_id) do update set due_on = excluded.due_on, due_time = excluded.due_time, set_by = excluded.set_by, set_at = now();
  end if;
  perform public.sys_log('agenda.date', 'tuya-suez', p_kind || ':' || p_id, jsonb_build_object('kind', p_kind, 'date', p_date, 'time', v_tm,
    'summary', case when p_date is null then 'شال الميعاد' else 'حدّد ميعاد ' || p_date::text || coalesce(' ' || v_tm, '') end));
  return json_build_object('ok', true);
end;
$$;
revoke execute on function public.sys_agenda_set(text, text, date, text) from public, anon;
grant execute on function public.sys_agenda_set(text, text, date, text) to authenticated;

-- p_who (admin only): an email = that person's agenda; null = everyone. Others always get their own.
-- items: late (any date in the past, still open) + today .. today+7. undated: open things with no date.
-- Every item: k (kind), id, on (date), tm (HH:MI), at (for sorting), title, who (client / place), phone, owner, owner_name, late, open (route), act.
create or replace function public.sys_my_agenda(p_who text default null)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_me     text := public.sys_my_email();
  v_admin  boolean;
  v_who    text := nullif(lower(btrim(coalesce(p_who, ''))), '');
  v_eff    text;
  v_all    boolean;
  v_crm    int;
  v_inst   int;
  v_today  date := (now() at time zone 'Africa/Cairo')::date;
  v_end    date;
  v_items  jsonb := '[]'::jsonb;
  v_part   jsonb;
  v_skip   text[] := '{}';
  v_people json;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  if not v_admin then v_who := null; end if;
  v_eff := coalesce(v_who, v_me);
  v_all := v_admin and v_who is null;
  v_crm := public.sys_crm_level();
  v_inst := public.sys_lvl('tuya-suez', 'installs');
  v_end := v_today + 7;

  -- 1) system tasks with a due time
  select coalesce(jsonb_agg(jsonb_build_object('k', 'task', 'id', t.id, 'on', (t.due_at at time zone 'Africa/Cairo')::date,
           'tm', to_char(t.due_at at time zone 'Africa/Cairo', 'HH24:MI'), 'at', t.due_at, 'title', t.title,
           'who', 'من ' || public.sys_name_of(t.assigned_by), 'owner', t.assignee, 'late', t.due_at < now(),
           'urgent', t.priority in ('high','urgent'), 'open', '#task/' || t.id, 'act', 'task_done')), '[]'::jsonb)
    into v_part
    from public.sys_tasks t
   where t.status in ('new','doing','blocked') and t.due_at is not null
     and (t.due_at at time zone 'Africa/Cairo')::date <= v_end
     and (case when v_all then true else t.assignee = v_eff end)
     and (v_all or v_who is not null or public.sys_task_role(t.id) is not null);
  v_items := v_items || v_part;

  if v_crm > 0 then
    -- 2) CRM tasks (calls, visits, collections …) from the old CRM
    begin
      select coalesce(jsonb_agg(jsonb_build_object(
               'k', case when t.type::text in ('do_visit','schedule_visit') then 'visit' when t.type::text = 'collect_payment' then 'collect'
                         when t.type::text = 'schedule_install' then 'install_plan' else 'crm' end,
               'id', t.id::text, 'on', (t.due_at at time zone 'Africa/Cairo')::date, 'tm', to_char(t.due_at at time zone 'Africa/Cairo', 'HH24:MI'),
               'at', t.due_at, 'title', coalesce(nullif(btrim(t.title::text), ''), t.type::text), 'type', t.type::text,
               'who', concat_ws(' · ', l.name::text, nullif(btrim(coalesce(l.area::text, '')), '')), 'phone', l.phone::text,
               'lead', l.id::text, 'owner', public.sys_crm_owner_email(t.assigned_to::text), 'late', t.due_at < now(),
               'open', case when l.id is null then '#ctasks' else '#lead/' || l.id::text end,
               'act', case when t.type::text in ('first_call','follow_up','schedule_visit','quote_follow_up') then 'crm_form' else 'open' end)), '[]'::jsonb)
        into v_part
        from public.sys_l_tasks t left join public.sys_l_leads l on l.id::text = t.lead_id::text
       where t.status::text = 'open' and t.due_at is not null and (t.due_at at time zone 'Africa/Cairo')::date <= v_end
         and (v_all or public.sys_crm_owner_email(t.assigned_to::text) = v_eff);
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'crm_tasks';
    end;

    -- 3) client follow-ups (next_follow_up), unless an open CRM task already covers that client
    begin
      select coalesce(jsonb_agg(jsonb_build_object('k', 'followup', 'id', x.id, 'on', x.nf, 'at', x.nf::timestamp at time zone 'Africa/Cairo',
               'title', 'متابعة', 'who', concat_ws(' · ', x.name, x.area), 'phone', x.phone, 'lead', x.id,
               'owner', x.owner, 'late', x.nf < v_today, 'open', '#lead/' || x.id, 'act', 'call')), '[]'::jsonb)
        into v_part
        from (select l.id::text as id, l.next_follow_up::date as nf, l.name::text as name, nullif(btrim(coalesce(l.area::text, '')), '') as area,
                     l.phone::text as phone,
                     coalesce(public.sys_crm_owner_email(l.assigned_to::text), nullif(lower(btrim(coalesce(l.created_by::text, ''))), '')) as owner,
                     lower(btrim(coalesce(l.created_by::text, ''))) as cb, public.sys_crm_owner_email(l.assigned_to::text) as ao
                from public.sys_l_leads l
               where l.next_follow_up is not null and coalesce(l.status::text, '') not in ('won','lost')
                 and l.next_follow_up::date <= v_end
                 and not exists (select 1 from public.sys_l_tasks t where t.lead_id::text = l.id::text and t.status::text = 'open')) x
       where v_all or x.cb = v_eff or x.ao = v_eff;
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'followups';
    end;

    -- 4) quotations sent and waiting for an answer (date = valid until)
    begin
      select coalesce(jsonb_agg(jsonb_build_object('k', 'quote', 'id', q.id::text, 'on', q.valid_until::date,
               'at', q.valid_until::date::timestamp at time zone 'Africa/Cairo',
               'title', 'عرض ' || coalesce(q.quote_number::text, '') || ' مستني رد', 'who', coalesce(q.client_name::text, l.name::text),
               'phone', l.phone::text, 'lead', l.id::text, 'amount', q.total,
               'owner', coalesce(nullif(lower(btrim(coalesce(q.created_by::text, ''))), ''), public.sys_crm_owner_email(l.assigned_to::text)),
               'late', q.valid_until::date < v_today, 'open', '#quote/' || q.id::text, 'act', 'call')), '[]'::jsonb)
        into v_part
        from public.sys_l_quotations q left join public.sys_l_leads l on l.id::text = q.lead_id::text
       where q.status::text = 'sent' and (q.valid_until is null or q.valid_until::date <= v_end)
         and (v_all or lower(coalesce(q.created_by::text, '')) = v_eff or public.sys_crm_owner_email(l.assigned_to::text) = v_eff);
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'quotes';
    end;

    -- 5) sales: delivery from stock not done yet / money still due (dates from sys_agenda_dates)
    begin
      with o as (
        select o.id, o.number, o.client_name, o.client_phone, o.total, o.paid, o.created_by,
               coalesce(lower(nullif(btrim(o.created_by), '')), public.sys_crm_owner_email(l.assigned_to::text)) as owner,
               public.sys_crm_owner_email(l.assigned_to::text) as ao
          from public.sys_sales_orders o left join public.sys_l_leads l on l.id::text = o.lead_id
         where o.status <> 'cancelled'
      ), mine as (select * from o where v_all or lower(coalesce(o.created_by, '')) = v_eff or o.ao = v_eff),
      rows as (
        select 'sale_deliver' as k, m.*, 'تسليم بيعة ' || m.number as title, null::numeric as amount from mine m
         where jsonb_array_length(coalesce((select x.items from public.sys_sales_orders x where x.id = m.id), '[]'::jsonb)) > 0
           and not exists (select 1 from public.sys_sale_deliveries d where d.order_id = m.id and d.returned_at is null)
        union all
        select 'sale_collect', m.*, 'تحصيل ' || m.number, m.total - m.paid from mine m where m.total > m.paid
      )
      select coalesce(jsonb_agg(jsonb_build_object('k', r.k, 'id', r.id, 'on', a.due_on, 'tm', a.due_time,
               'at', case when a.due_on is null then null else (a.due_on + coalesce(a.due_time, '00:00')::time) at time zone 'Africa/Cairo' end,
               'title', r.title, 'who', r.client_name, 'phone', r.client_phone, 'amount', r.amount, 'owner', r.owner,
               'late', a.due_on < v_today, 'open', '#sale/' || r.id, 'act', 'call', 'dated', a.due_on is not null)), '[]'::jsonb)
        into v_part
        from rows r left join public.sys_agenda_dates a on a.ref_kind = r.k and a.ref_id = r.id::text
       where a.due_on is null or a.due_on <= v_end;
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'sales';
    end;
  end if;

  -- 6) installations (the technician's, or the ones he registered)
  if v_inst > 0 then
    begin
      select coalesce(jsonb_agg(jsonb_build_object('k', 'install', 'id', i.id::text, 'on', i.scheduled_date::date,
               'tm', substring(coalesce(i.scheduled_time::text, '') from '^\d{1,2}:\d{2}'),
               'at', case when i.scheduled_date is null then null else i.scheduled_date::date::timestamp at time zone 'Africa/Cairo' end,
               'title', case when i.status::text = 'in_progress' then 'تركيب (شغال)' else 'تركيب' end,
               'who', concat_ws(' · ', i.customer_name::text, nullif(btrim(coalesce(i.area::text, '')), ''), nullif(btrim(coalesce(i.address::text, '')), '')),
               'phone', i.phone::text, 'owner', public.sys_crm_owner_email(i.technician::text),
               'tech', nullif(btrim(coalesce(i.technician::text, '')), ''),
               'late', i.scheduled_date::date < v_today, 'open', '#install/' || i.id::text, 'act', 'call', 'dated', i.scheduled_date is not null)), '[]'::jsonb)
        into v_part
        from public.sys_l_installations i
       where i.status::text in ('pending','in_progress') and (i.scheduled_date is null or i.scheduled_date::date <= v_end)
         and (v_all or public.sys_crm_owner_email(i.technician::text) = v_eff or lower(coalesce(i.created_by::text, '')) = v_eff);
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'installs';
    end;
  end if;

  -- 7) purchases not received yet
  begin
    select coalesce(jsonb_agg(jsonb_build_object('k', 'purchase_receive', 'id', p.id, 'on', a.due_on, 'tm', a.due_time,
             'at', case when a.due_on is null then null else (a.due_on + coalesce(a.due_time, '00:00')::time) at time zone 'Africa/Cairo' end,
             'title', 'استلام ' || p.number, 'who', s.name, 'phone', to_jsonb(s) ->> 'phone', 'owner', lower(p.created_by),
             'late', a.due_on < v_today, 'open', '#purchase/' || p.id, 'act', 'open', 'dated', a.due_on is not null)), '[]'::jsonb)
      into v_part
      from public.sys_purchases p join public.sys_suppliers s on s.id = p.supplier_id
      left join public.sys_agenda_dates a on a.ref_kind = 'purchase_receive' and a.ref_id = p.id::text
     where p.status = 'open' and p.received_at is null and public.sys_can(p.company, 'purchasing', 'view')
       and (a.due_on is null or a.due_on <= v_end)
       and (v_all or lower(coalesce(p.created_by, '')) = v_eff or (v_who is null and public.sys_can(p.company, 'purchasing', 'edit')));
    v_items := v_items || v_part;
  exception when others then v_skip := v_skip || 'purchases';
  end;

  -- 8) imports on the way (admin + finance viewers only, never in someone else's filtered view)
  if public.sys_import_can() and (v_who is null or v_who = v_me) then
    begin
      select coalesce(jsonb_agg(jsonb_build_object('k', 'import_stage', 'id', i.id, 'on', a.due_on, 'tm', a.due_time,
               'at', case when a.due_on is null then null else (a.due_on + coalesce(a.due_time, '00:00')::time) at time zone 'Africa/Cairo' end,
               'title', 'استيراد ' || i.number || ' — ' || case i.stage when 'ordered' then 'اتطلب' when 'partly_paid' then 'اتدفع جزء'
                          when 'shipped' then 'اتشحن' when 'customs' then 'في الجمارك' when 'arrived' then 'وصل' else i.stage end,
               'who', coalesce(i.supplier_name, i.ref), 'stage', i.stage, 'owner', lower(i.created_by),
               'late', a.due_on < v_today, 'open', '#import/' || i.id, 'act', 'open', 'dated', a.due_on is not null)), '[]'::jsonb)
        into v_part
        from public.sys_imports i left join public.sys_agenda_dates a on a.ref_kind = 'import_stage' and a.ref_id = i.id::text
       where i.stage not in ('received','cancelled') and (a.due_on is null or a.due_on <= v_end);
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'imports';
    end;
  end if;

  if v_admin then
    select coalesce(json_agg(json_build_object('email', x.e, 'name', public.sys_name_of(x.e)) order by public.sys_name_of(x.e)), '[]'::json) into v_people
      from (select a.email as e from public.sys_admins a union select p.email from public.sys_permissions p) x;
  end if;

  return json_build_object(
    'today', v_today, 'tomorrow', v_today + 1, 'end', v_end, 'now', now(),
    'is_admin', v_admin, 'who', v_who, 'who_name', case when v_who is null then null else public.sys_name_of(v_who) end, 'people', v_people,
    'items', (select coalesce(json_agg(e.j || jsonb_build_object('owner_name', public.sys_name_of(e.j ->> 'owner'))
                order by (e.j ->> 'late')::boolean desc, (e.j ->> 'on')::date, (e.j ->> 'at')::timestamptz nulls last, e.j ->> 'title'), '[]'::json)
                from (select j from jsonb_array_elements(v_items) j where j ->> 'on' is not null limit 600) e),
    'undated', (select coalesce(json_agg(e.j || jsonb_build_object('owner_name', public.sys_name_of(e.j ->> 'owner')) order by e.j ->> 'k', e.j ->> 'title'), '[]'::json)
                from (select j from jsonb_array_elements(v_items) j where j ->> 'on' is null limit 200) e),
    'skipped', v_skip);
end;
$$;
revoke execute on function public.sys_my_agenda(text) from public, anon;
grant execute on function public.sys_my_agenda(text) to authenticated;

-- speed: the agenda filters these on every home load
create index if not exists sys_tasks_agenda_idx on public.sys_tasks (assignee, due_at) where status in ('new','doing','blocked');
create index if not exists sys_purchases_open_idx on public.sys_purchases (company) where status = 'open' and received_at is null;

-- #####################################################################################
-- ## from AIX migration 128_sys_schedule.sql
-- #####################################################################################
drop function if exists public.sys_my_agenda(text);

-- p_who (admin only): an email = that person's agenda; null = everyone. Others always get their own.
-- items: late (any date in the past, still open) + today .. today+7. undated: open things with no date.
-- Every item: k (kind), id, on (date), tm (HH:MI), at (for sorting), title, who (client / place), phone, owner, owner_name, late, open (route), act.
create or replace function public.sys_my_agenda(p_who text default null, p_from date default null, p_to date default null)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_me     text := public.sys_my_email();
  v_admin  boolean;
  v_who    text := nullif(lower(btrim(coalesce(p_who, ''))), '');
  v_eff    text;
  v_all    boolean;
  v_crm    int;
  v_inst   int;
  v_today  date := (now() at time zone 'Africa/Cairo')::date;
  v_end    date;
  v_from   date;
  v_rng    boolean := p_from is not null;
  v_casg   boolean;
  v_items  jsonb := '[]'::jsonb;
  v_part   jsonb;
  v_skip   text[] := '{}';
  v_people json;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  if not v_admin then v_who := null; end if;
  v_eff := coalesce(v_who, v_me);
  v_all := v_admin and v_who is null;
  v_crm := public.sys_crm_level();
  v_inst := public.sys_lvl('tuya-suez', 'installs');
  -- no range: late + the next 7 days + undated (the list). A range (the calendar): those days only, done ones too, max 62 days.
  if v_rng then
    v_from := p_from; v_end := coalesce(p_to, p_from + 6);
    if v_end < v_from or v_end - v_from > 62 then raise exception 'bad range'; end if;
  else
    v_end := v_today + 7;
  end if;
  v_casg := v_admin or v_crm >= 3 or v_inst >= 3;

  -- 1) system tasks with a due time
  select coalesce(jsonb_agg(jsonb_build_object('k', 'task', 'id', t.id, 'on', (t.due_at at time zone 'Africa/Cairo')::date,
           'tm', to_char(t.due_at at time zone 'Africa/Cairo', 'HH24:MI'), 'at', t.due_at, 'title', t.title,
           'who', 'من ' || public.sys_name_of(t.assigned_by), 'owner', t.assignee, 'late', t.due_at < now() and t.status in ('new','doing','blocked'),
           'done', t.status in ('review','done'), 'asg', t.status in ('new','doing','blocked') and (v_admin or public.sys_task_role(t.id) = 'manager'),
           'urgent', t.priority in ('high','urgent'), 'open', '#task/' || t.id, 'act', 'task_done')), '[]'::jsonb)
    into v_part
    from public.sys_tasks t
   where (t.status in ('new','doing','blocked') or (v_rng and t.status in ('review','done'))) and t.due_at is not null
     and (t.due_at at time zone 'Africa/Cairo')::date <= v_end and (not v_rng or (t.due_at at time zone 'Africa/Cairo')::date >= v_from)
     and (case when v_all then true else t.assignee = v_eff end)
     and (v_all or v_who is not null or public.sys_task_role(t.id) is not null);
  v_items := v_items || v_part;

  if v_crm > 0 then
    -- 2) CRM tasks (calls, visits, collections …) from the old CRM
    begin
      select coalesce(jsonb_agg(jsonb_build_object(
               'k', case when t.type::text in ('do_visit','schedule_visit') then 'visit' when t.type::text = 'collect_payment' then 'collect'
                         when t.type::text = 'schedule_install' then 'install_plan' else 'crm' end,
               'id', t.id::text, 'on', (t.due_at at time zone 'Africa/Cairo')::date, 'tm', to_char(t.due_at at time zone 'Africa/Cairo', 'HH24:MI'),
               'at', t.due_at, 'title', coalesce(nullif(btrim(t.title::text), ''), t.type::text), 'type', t.type::text,
               'who', concat_ws(' · ', l.name::text, nullif(btrim(coalesce(l.area::text, '')), '')), 'phone', l.phone::text,
               'lead', l.id::text, 'owner', public.sys_crm_owner_email(t.assigned_to::text), 'late', t.due_at < now() and t.status::text = 'open',
               'done', t.status::text <> 'open', 'asg', t.status::text = 'open' and v_crm >= 3,
               'open', case when l.id is null then '#ctasks' else '#lead/' || l.id::text end,
               'act', case when t.type::text in ('first_call','follow_up','schedule_visit','quote_follow_up') then 'crm_form' else 'open' end)), '[]'::jsonb)
        into v_part
        from public.sys_l_tasks t left join public.sys_l_leads l on l.id::text = t.lead_id::text
       where (t.status::text = 'open' or (v_rng and t.status::text = 'done')) and t.due_at is not null
         and (t.due_at at time zone 'Africa/Cairo')::date <= v_end and (not v_rng or (t.due_at at time zone 'Africa/Cairo')::date >= v_from)
         and (v_all or public.sys_crm_owner_email(t.assigned_to::text) = v_eff);
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'crm_tasks';
    end;

    -- 3) client follow-ups (next_follow_up), unless an open CRM task already covers that client
    begin
      select coalesce(jsonb_agg(jsonb_build_object('k', 'followup', 'id', x.id, 'on', x.nf, 'at', x.nf::timestamp at time zone 'Africa/Cairo',
               'title', 'متابعة', 'who', concat_ws(' · ', x.name, x.area), 'phone', x.phone, 'lead', x.id,
               'owner', x.owner, 'late', x.nf < v_today, 'asg', v_crm >= 3, 'open', '#lead/' || x.id, 'act', 'call')), '[]'::jsonb)
        into v_part
        from (select l.id::text as id, l.next_follow_up::date as nf, l.name::text as name, nullif(btrim(coalesce(l.area::text, '')), '') as area,
                     l.phone::text as phone,
                     coalesce(public.sys_crm_owner_email(l.assigned_to::text), nullif(lower(btrim(coalesce(l.created_by::text, ''))), '')) as owner,
                     lower(btrim(coalesce(l.created_by::text, ''))) as cb, public.sys_crm_owner_email(l.assigned_to::text) as ao
                from public.sys_l_leads l
               where l.next_follow_up is not null and coalesce(l.status::text, '') not in ('won','lost')
                 and l.next_follow_up::date <= v_end and (not v_rng or l.next_follow_up::date >= v_from)
                 and not exists (select 1 from public.sys_l_tasks t where t.lead_id::text = l.id::text and t.status::text = 'open')) x
       where v_all or x.cb = v_eff or x.ao = v_eff;
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'followups';
    end;

    -- 4) quotations sent and waiting for an answer (date = valid until)
    begin
      select coalesce(jsonb_agg(jsonb_build_object('k', 'quote', 'id', q.id::text, 'on', q.valid_until::date,
               'at', q.valid_until::date::timestamp at time zone 'Africa/Cairo',
               'title', 'عرض ' || coalesce(q.quote_number::text, '') || ' مستني رد', 'who', coalesce(q.client_name::text, l.name::text),
               'phone', l.phone::text, 'lead', l.id::text, 'amount', q.total,
               'owner', coalesce(nullif(lower(btrim(coalesce(q.created_by::text, ''))), ''), public.sys_crm_owner_email(l.assigned_to::text)),
               'late', q.valid_until::date < v_today, 'asg', v_crm >= 3 and l.id is not null, 'open', '#quote/' || q.id::text, 'act', 'call')), '[]'::jsonb)
        into v_part
        from public.sys_l_quotations q left join public.sys_l_leads l on l.id::text = q.lead_id::text
       where q.status::text = 'sent' and ((q.valid_until is null and not v_rng) or (q.valid_until::date <= v_end and (not v_rng or q.valid_until::date >= v_from)))
         and (v_all or lower(coalesce(q.created_by::text, '')) = v_eff or public.sys_crm_owner_email(l.assigned_to::text) = v_eff);
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'quotes';
    end;

    -- 5) sales: delivery from stock not done yet / money still due (dates from sys_agenda_dates)
    begin
      with o as (
        select o.id, o.number, o.client_name, o.client_phone, o.total, o.paid, o.created_by, o.lead_id,
               coalesce(lower(nullif(btrim(o.created_by), '')), public.sys_crm_owner_email(l.assigned_to::text)) as owner,
               public.sys_crm_owner_email(l.assigned_to::text) as ao
          from public.sys_sales_orders o left join public.sys_l_leads l on l.id::text = o.lead_id
         where o.status <> 'cancelled'
      ), mine as (select * from o where v_all or lower(coalesce(o.created_by, '')) = v_eff or o.ao = v_eff),
      rows as (
        select 'sale_deliver' as k, m.*, 'تسليم بيعة ' || m.number as title, null::numeric as amount from mine m
         where jsonb_array_length(coalesce((select x.items from public.sys_sales_orders x where x.id = m.id), '[]'::jsonb)) > 0
           and not exists (select 1 from public.sys_sale_deliveries d where d.order_id = m.id and d.returned_at is null)
        union all
        select 'sale_collect', m.*, 'تحصيل ' || m.number, m.total - m.paid from mine m where m.total > m.paid
      )
      select coalesce(jsonb_agg(jsonb_build_object('k', r.k, 'id', r.id, 'on', a.due_on, 'tm', a.due_time,
               'at', case when a.due_on is null then null else (a.due_on + coalesce(a.due_time, '00:00')::time) at time zone 'Africa/Cairo' end,
               'title', r.title, 'who', r.client_name, 'phone', r.client_phone, 'amount', r.amount, 'owner', r.owner,
               'late', a.due_on < v_today, 'lead', r.lead_id, 'asg', v_crm >= 3 and r.lead_id is not null,
               'open', '#sale/' || r.id, 'act', 'call', 'dated', a.due_on is not null)), '[]'::jsonb)
        into v_part
        from rows r left join public.sys_agenda_dates a on a.ref_kind = r.k and a.ref_id = r.id::text
       where (a.due_on is null and not v_rng) or (a.due_on <= v_end and (not v_rng or a.due_on >= v_from));
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'sales';
    end;
  end if;

  -- 6) installations (the technician's, or the ones he registered)
  if v_inst > 0 then
    begin
      select coalesce(jsonb_agg(jsonb_build_object('k', 'install', 'id', i.id::text, 'on', i.scheduled_date::date,
               'tm', substring(coalesce(i.scheduled_time::text, '') from '^\d{1,2}:\d{2}'),
               'at', case when i.scheduled_date is null then null else i.scheduled_date::date::timestamp at time zone 'Africa/Cairo' end,
               'title', case i.status::text when 'in_progress' then 'تركيب (شغال)' when 'done' then 'تركيب (خلص)' else 'تركيب' end,
               'who', concat_ws(' · ', i.customer_name::text, nullif(btrim(coalesce(i.area::text, '')), ''), nullif(btrim(coalesce(i.address::text, '')), '')),
               'phone', i.phone::text, 'owner', public.sys_crm_owner_email(i.technician::text),
               'tech', nullif(btrim(coalesce(i.technician::text, '')), ''),
               'late', i.scheduled_date::date < v_today and i.status::text <> 'done', 'done', i.status::text = 'done',
               'asg', i.status::text <> 'done' and v_inst >= 3, 'open', '#install/' || i.id::text, 'act', 'call', 'dated', i.scheduled_date is not null)), '[]'::jsonb)
        into v_part
        from public.sys_l_installations i
       where (i.status::text in ('pending','in_progress') or (v_rng and i.status::text = 'done'))
         and ((i.scheduled_date is null and not v_rng) or (i.scheduled_date::date <= v_end and (not v_rng or i.scheduled_date::date >= v_from)))
         and (v_all or public.sys_crm_owner_email(i.technician::text) = v_eff or lower(coalesce(i.created_by::text, '')) = v_eff);
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'installs';
    end;
  end if;

  -- 7) purchases not received yet
  begin
    select coalesce(jsonb_agg(jsonb_build_object('k', 'purchase_receive', 'id', p.id, 'on', a.due_on, 'tm', a.due_time,
             'at', case when a.due_on is null then null else (a.due_on + coalesce(a.due_time, '00:00')::time) at time zone 'Africa/Cairo' end,
             'title', 'استلام ' || p.number, 'who', s.name, 'phone', to_jsonb(s) ->> 'phone', 'owner', lower(p.created_by),
             'late', a.due_on < v_today, 'open', '#purchase/' || p.id, 'act', 'open', 'dated', a.due_on is not null)), '[]'::jsonb)
      into v_part
      from public.sys_purchases p join public.sys_suppliers s on s.id = p.supplier_id
      left join public.sys_agenda_dates a on a.ref_kind = 'purchase_receive' and a.ref_id = p.id::text
     where p.status = 'open' and p.received_at is null and public.sys_can(p.company, 'purchasing', 'view')
       and ((a.due_on is null and not v_rng) or (a.due_on <= v_end and (not v_rng or a.due_on >= v_from)))
       and (v_all or lower(coalesce(p.created_by, '')) = v_eff or (v_who is null and public.sys_can(p.company, 'purchasing', 'edit')));
    v_items := v_items || v_part;
  exception when others then v_skip := v_skip || 'purchases';
  end;

  -- 8) imports on the way (admin + finance viewers only, never in someone else's filtered view)
  if public.sys_import_can() and (v_who is null or v_who = v_me) then
    begin
      select coalesce(jsonb_agg(jsonb_build_object('k', 'import_stage', 'id', i.id, 'on', a.due_on, 'tm', a.due_time,
               'at', case when a.due_on is null then null else (a.due_on + coalesce(a.due_time, '00:00')::time) at time zone 'Africa/Cairo' end,
               'title', 'استيراد ' || i.number || ' — ' || case i.stage when 'ordered' then 'اتطلب' when 'partly_paid' then 'اتدفع جزء'
                          when 'shipped' then 'اتشحن' when 'customs' then 'في الجمارك' when 'arrived' then 'وصل' else i.stage end,
               'who', coalesce(i.supplier_name, i.ref), 'stage', i.stage, 'owner', lower(i.created_by),
               'late', a.due_on < v_today, 'open', '#import/' || i.id, 'act', 'open', 'dated', a.due_on is not null)), '[]'::jsonb)
        into v_part
        from public.sys_imports i left join public.sys_agenda_dates a on a.ref_kind = 'import_stage' and a.ref_id = i.id::text
       where i.stage not in ('received','cancelled') and ((a.due_on is null and not v_rng) or (a.due_on <= v_end and (not v_rng or a.due_on >= v_from)));
      v_items := v_items || v_part;
    exception when others then v_skip := v_skip || 'imports';
    end;
  end if;

  if v_casg then
    select coalesce(json_agg(json_build_object('email', x.e, 'name', public.sys_name_of(x.e)) order by public.sys_name_of(x.e)), '[]'::json) into v_people
      from (select a.email as e from public.sys_admins a union select p.email from public.sys_permissions p) x;
  end if;

  return json_build_object(
    'today', v_today, 'tomorrow', v_today + 1, 'from', v_from, 'end', v_end, 'now', now(), 'can_assign', v_casg,
    'is_admin', v_admin, 'who', v_who, 'who_name', case when v_who is null then null else public.sys_name_of(v_who) end, 'people', v_people,
    'items', (select coalesce(json_agg(e.j || jsonb_build_object('owner_name', public.sys_name_of(e.j ->> 'owner'))
                order by (e.j ->> 'late')::boolean desc, (e.j ->> 'on')::date, (e.j ->> 'at')::timestamptz nulls last, e.j ->> 'title'), '[]'::json)
                from (select j from jsonb_array_elements(v_items) j where j ->> 'on' is not null limit 1500) e),
    'undated', case when v_rng then '[]'::json else (select coalesce(json_agg(e.j || jsonb_build_object('owner_name', public.sys_name_of(e.j ->> 'owner')) order by e.j ->> 'k', e.j ->> 'title'), '[]'::json)
                from (select j from jsonb_array_elements(v_items) j where j ->> 'on' is null limit 200) e) end,
    'skipped', v_skip);
end;
$$;
revoke execute on function public.sys_my_agenda(text, date, date) from public, anon;
grant execute on function public.sys_my_agenda(text, date, date) to authenticated;


-- «حوّل لـ»: one or many items of the calendar / the list to one person. The real owner changes in the item's own table:
--   task                          sys_tasks.assignee            (admin, or whoever gave the task)
--   crm / visit / collect / install_plan   tasks.assigned_to (the old CRM's client tasks)   (sales approve or admin)
--   followup / quote / sale_deliver / sale_collect   leads.assigned_to (the client's owner)   (sales approve or admin)
--   install                       installations.technician      (installs approve or admin)
-- p_items: [{"k": kind, "id": text}] (max 100). Every change goes to sys_audit with the old owner, and the new person
-- gets a push (tasks: the task trigger already sends «مهمة جديدة»; the rest: one notification for the batch).
create or replace function public.sys_agenda_assign(p_items jsonb, p_to text)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_to    text := lower(btrim(coalesce(p_to, '')));
  v_admin boolean := public.sys_is_admin();
  v_crm   int := public.sys_crm_level();
  v_inst  int := public.sys_lvl('tuya-suez', 'installs');
  it      jsonb;
  v_k     text;
  v_id    text;
  v_old   text;
  v_lead  text;
  v_title text;
  v_done  int := 0;
  v_other int := 0;
  v_skip  jsonb := '[]'::jsonb;
  v_why   text;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  if not (v_admin or v_crm >= 3 or v_inst >= 3 or exists (select 1 from public.sys_tasks t where t.assigned_by = v_me)) then raise exception 'not allowed'; end if;
  if jsonb_typeof(coalesce(p_items, 'null'::jsonb)) <> 'array' or jsonb_array_length(p_items) = 0 then raise exception 'nothing selected'; end if;
  if jsonb_array_length(p_items) > 100 then raise exception 'too many items'; end if;
  if v_to !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'bad email'; end if;
  if not exists (select 1 from public.sys_admins a where a.email = v_to union all select 1 from public.sys_permissions p where p.email = v_to) then
    raise exception 'person not found';
  end if;

  for it in select value from jsonb_array_elements(p_items) loop
    v_k := it ->> 'k'; v_id := it ->> 'id'; v_why := null; v_old := null; v_title := null;
    begin
      if v_k = 'task' then
        select t.assignee, t.title into v_old, v_title from public.sys_tasks t
         where t.id::text = v_id and t.status in ('new','doing','blocked') for update;
        if not found then v_why := 'مش موجودة أو مقفولة';
        elsif not (v_admin or public.sys_task_role(v_id::uuid) = 'manager') then v_why := 'مش من صلاحيتك';
        elsif v_old is distinct from v_to then
          update public.sys_tasks set assignee = v_to, updated_at = now() where id::text = v_id;
          insert into public.sys_task_comments (task_id, by_email, kind, body)
          values (v_id::uuid, v_me, 'status', 'اتحوّلت من ' || public.sys_name_of(v_old) || ' لـ ' || public.sys_name_of(v_to));
        end if;
      elsif v_k in ('crm','visit','collect','install_plan') then
        if not (v_admin or v_crm >= 3) then v_why := 'مش من صلاحيتك';
        else
          select t.assigned_to::text, coalesce(t.title::text, t.type::text) into v_old, v_title from public.sys_l_tasks t where t.id::text = v_id and t.status::text = 'open';
          if not found then v_why := 'مش موجودة أو مقفولة';
          else update public.sys_l_tasks t set assigned_to = v_to where t.id::text = v_id and t.status::text = 'open'; v_other := v_other + 1; end if;
        end if;
      elsif v_k in ('followup','quote','sale_deliver','sale_collect') then
        if not (v_admin or v_crm >= 3) then v_why := 'مش من صلاحيتك';
        else
          v_lead := case v_k when 'followup' then v_id
                             when 'quote' then (select q.lead_id::text from public.sys_l_quotations q where q.id::text = v_id)
                             else (select o.lead_id from public.sys_sales_orders o where o.id::text = v_id) end;
          select l.assigned_to::text, l.name::text into v_old, v_title from public.sys_l_leads l where l.id::text = v_lead;
          if not found then v_why := 'مالوش عميل يتحوّل';
          else update public.sys_l_leads l set assigned_to = v_to where l.id::text = v_lead; v_old := coalesce(v_old, ''); v_other := v_other + 1; end if;
        end if;
      elsif v_k = 'install' then
        if not (v_admin or v_inst >= 3) then v_why := 'مش من صلاحيتك';
        else
          select i.technician::text, i.customer_name::text into v_old, v_title from public.sys_l_installations i
           where i.id::text = v_id and i.status::text in ('pending','in_progress');
          if not found then v_why := 'مش موجود أو خلص';
          else update public.sys_l_installations i set technician = v_to, updated_at = now() where i.id::text = v_id; v_other := v_other + 1; end if;
        end if;
      else
        v_why := 'النوع ده مالوش مسؤول يتحوّل';
      end if;
    exception when others then v_why := 'حصل خطأ: ' || left(sqlerrm, 120);
    end;
    if v_why is null then
      v_done := v_done + 1;
      perform public.sys_log('agenda.assign', 'tuya-suez', v_k || ':' || v_id, jsonb_build_object(
        'summary', 'حوّل «' || coalesce(v_title, v_k) || '» من ' || coalesce(nullif(public.sys_name_of(public.sys_crm_owner_email(v_old)), ''), nullif(v_old, ''), 'محدش')
                   || ' لـ ' || public.sys_name_of(v_to), 'kind', v_k, 'id', v_id, 'from', v_old, 'to', v_to, 'lead', v_lead));
    else
      v_skip := v_skip || jsonb_build_array(jsonb_build_object('k', v_k, 'id', v_id, 'why', v_why));
    end if;
  end loop;

  if v_other > 0 then
    perform public.sys_notify('tuya-suez', array[v_to], v_me, 'agenda.assign', 'اتحوّلك ' || v_other || ' حاجة — Tuya Suez',
      public.sys_name_of(v_me) || ' حوّلك ' || v_other || ' بند — شوف جدولك', jsonb_build_object('route', 'agenda'));
  end if;
  return json_build_object('done', v_done, 'skipped', v_skip);
end;
$$;
revoke execute on function public.sys_agenda_assign(jsonb, text) from public, anon;
grant execute on function public.sys_agenda_assign(jsonb, text) to authenticated;

commit;
