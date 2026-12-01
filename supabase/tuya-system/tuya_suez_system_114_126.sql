-- =====================================================================================
-- Tuya Suez — «نظام الشركة» — سكريبت واحد (AIX migrations 114 → 126 متحوّلة لتويا سويس)
-- لم يُنفّذ — عبدالله يضغط Run بنفسه | NOT RUN YET.
--
-- المشروع: Supabase بتاع Jaguar / Tuya Suez  (ref: snrsfpprlynixotjipmo)  — مش مشروع AIX.
-- SQL Editor: https://supabase.com/dashboard/project/snrsfpprlynixotjipmo/sql/new
-- الملف ده متولّد من supabase/tuya-system/build.mjs — ما تعدّلوش بإيدك، عدّل المولّد وشغّله تاني.
--
-- الفصل عن Jaguar:
--   الجداول القديمة (leads, follow_ups, quotations, quotation_items, products, inventory_items, installations,
--   installation_items, installation_photos, team_members) مشتركة بين Jaguar و Tuya Suez ومتفصلة بعمود company (migration 004).
--   دوال النظام (sys_*) SECURITY DEFINER يعني بتعدّي الـ RLS، فكل دالة بتقرا/تكتب من view اسمه sys_l_<الجدول>
--   فيه صفوف company = 'tuya-suez' بس (WITH CHECK OPTION). صف Jaguar مستحيل يتقري أو يتكتب من نظام تويا.
--
-- اللي بيتغيّر في الجداول القديمة (إضافة بس — ولا صف بيتعدّل ولا بيتمسح):
--   leads.created_by                                                   (عمود جديد فاضي)
--   quotations.discount_status / discount_requested_by / discount_requested_at / discount_note   (أعمدة جديدة فاضية)
--   trigger واحد على quotations: الأعمدة الأربعة دي بتتكتب من دوال النظام بس (مش من الـ API مباشرة).
--   الـ CRM القديم (/tuya-suez و /crm) مش بيبعت الأعمدة دي، فبيفضل شغال زي ما هو.
--
-- جديد (كله sys_): جداول ودوال النظام + sys_l_tasks / sys_l_interactions / sys_l_decisions / sys_l_app_settings (فاضية).
-- آمن لو اتشغّل مرتين. transaction واحدة: لو أي حاجة فشلت، ولا حاجة بتتغيّر.
-- =====================================================================================

begin;

-- ---------- 0.1 stop early if this is not the project we think it is ----------
do $$
declare t text;
begin
  foreach t in array array['leads','follow_ups','products','quotations','quotation_items','inventory_items',
                           'installations','installation_items','installation_photos','team_members'] loop
    if to_regclass('public.' || t) is null then
      raise exception 'STOP: public.% is missing — this is not the Jaguar / Tuya Suez project', t;
    end if;
    if not exists (select 1 from information_schema.columns c
                    where c.table_schema = 'public' and c.table_name = t and c.column_name = 'company') then
      raise exception 'STOP: public.% has no company column — the data is not split by company, nothing was changed', t;
    end if;
  end loop;
  -- this script is the base (114 → 126). Once a later script is installed it must not run again: it would take their functions away
  if to_regclass('public.sys_agenda_dates') is not null then
    raise exception 'STOP: tuya_suez_127_128.sql is already installed on this database — the base script is not needed again, nothing was changed';
  end if;
  if to_regclass('public.sys_companies') is not null then
    if exists (select 1 from public.sys_companies c where c.id <> 'tuya-suez') then
      raise exception 'STOP: public.sys_companies already holds another company — nothing was changed';
    end if;
  end if;
end $$;

-- ---------- 0.2 columns the system needs on the old tables (added empty; no existing value is touched) ----------
alter table public.leads add column if not exists created_by text;
alter table public.quotations add column if not exists discount_status text;
alter table public.quotations add column if not exists discount_requested_by text;
alter table public.quotations add column if not exists discount_requested_at timestamptz;
alter table public.quotations add column if not exists discount_note text;

-- the discount approval columns are written by the system's functions only, never straight from the API
create or replace function public.sys_l_quotations_guard()
returns trigger language plpgsql set search_path = '' as $$
begin
  if current_user not in ('authenticated', 'anon') then return new; end if;
  if tg_op = 'INSERT' then
    new.discount_status := null; new.discount_requested_by := null; new.discount_requested_at := null; new.discount_note := null;
  else
    new.discount_status := old.discount_status; new.discount_requested_by := old.discount_requested_by;
    new.discount_requested_at := old.discount_requested_at; new.discount_note := old.discount_note;
  end if;
  return new;
end;
$$;
revoke execute on function public.sys_l_quotations_guard() from public, anon, authenticated;
drop trigger if exists sys_l_quotations_guard on public.quotations;
create trigger sys_l_quotations_guard before insert or update on public.quotations
  for each row execute function public.sys_l_quotations_guard();

-- ---------- 0.3 the Tuya Suez slice of each shared table ----------
-- security_invoker: the view never gives more than the caller already has; no grants: only the sys_* functions use them.
create or replace view public.sys_l_leads with (security_invoker = true) as
  select * from public.leads where company = 'tuya-suez' with cascaded check option;
create or replace view public.sys_l_follow_ups with (security_invoker = true) as
  select * from public.follow_ups where company = 'tuya-suez' with cascaded check option;
create or replace view public.sys_l_products with (security_invoker = true) as
  select * from public.products where company = 'tuya-suez' with cascaded check option;
create or replace view public.sys_l_quotations with (security_invoker = true) as
  select * from public.quotations where company = 'tuya-suez' with cascaded check option;
create or replace view public.sys_l_quotation_items with (security_invoker = true) as
  select * from public.quotation_items where company = 'tuya-suez' with cascaded check option;
create or replace view public.sys_l_inventory_items with (security_invoker = true) as
  select * from public.inventory_items where company = 'tuya-suez' with cascaded check option;
create or replace view public.sys_l_installations with (security_invoker = true) as
  select * from public.installations where company = 'tuya-suez' with cascaded check option;
create or replace view public.sys_l_installation_items with (security_invoker = true) as
  select * from public.installation_items where company = 'tuya-suez' with cascaded check option;
create or replace view public.sys_l_installation_photos with (security_invoker = true) as
  select * from public.installation_photos where company = 'tuya-suez' with cascaded check option;
-- AIX calls the person's name «name»; here it is display_name
create or replace view public.sys_l_team_members with (security_invoker = true) as
  select email, role, display_name as name, added_at, company
    from public.team_members where company = 'tuya-suez' with cascaded check option;

do $$
declare t text;
begin
  foreach t in array array['leads','follow_ups','products','quotations','quotation_items','inventory_items',
                           'installations','installation_items','installation_photos','team_members'] loop
    -- a row written through the view is always a Tuya Suez row, whoever the caller is
    execute format('alter view public.%I alter column company set default ''tuya-suez''', 'sys_l_' || t);
    execute format('revoke all on public.%I from public, anon, authenticated', 'sys_l_' || t);
  end loop;
end $$;
-- Tuya Suez quotation numbers are Q-…, from the same counter the old CRM uses
alter view public.sys_l_quotations alter column quote_number
  set default ('Q-' || nextval('public.quote_number_seq')::text);

-- is this id a Tuya Suez installation? (used by the storage policies of the shared install-photos bucket)
create or replace function public.sys_l_is_installation(p_id text)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.sys_l_installations i where i.id::text = p_id);
$$;
revoke execute on function public.sys_l_is_installation(text) from public, anon;
grant execute on function public.sys_l_is_installation(text) to authenticated;

-- ---------- 0.4 CRM tables that only the AIX project had (here they start empty) ----------
create table if not exists public.sys_l_tasks (          -- client tasks (AIX: public.tasks)
  id           uuid primary key default gen_random_uuid(),
  created_at   timestamptz not null default now(),
  lead_id      uuid references public.leads(id) on delete cascade,
  type         text,
  title        text,
  instructions text,
  due_at       timestamptz,
  assigned_to  text,
  status       text not null default 'open',
  done_at      timestamptz,
  done_by      text
);
create index if not exists sys_l_tasks_lead_idx on public.sys_l_tasks (lead_id);
create index if not exists sys_l_tasks_open_idx on public.sys_l_tasks (due_at) where status = 'open';

create table if not exists public.sys_l_interactions (   -- calls / visits (AIX: public.interactions)
  id          uuid primary key default gen_random_uuid(),
  created_at  timestamptz not null default now(),
  lead_id     uuid not null references public.leads(id) on delete cascade,
  channel     text,
  outcome     text,
  note        text,
  next_at     timestamptz,
  done_by     text,
  lost_reason text
);
create index if not exists sys_l_interactions_lead_idx on public.sys_l_interactions (lead_id, created_at desc);

create table if not exists public.sys_l_decisions (      -- pending decisions (AIX: public.decisions)
  id         uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  title      text,
  status     text not null default 'pending'
);

create table if not exists public.sys_l_app_settings (   -- price switches (AIX: public.app_settings), one row
  id            int primary key check (id = 1),
  free_price    boolean not null default false,
  free_discount boolean not null default false,
  updated_at    timestamptz not null default now()
);
insert into public.sys_l_app_settings (id) values (1) on conflict (id) do nothing;

alter table public.sys_l_tasks        enable row level security;
alter table public.sys_l_interactions enable row level security;
alter table public.sys_l_decisions    enable row level security;
alter table public.sys_l_app_settings enable row level security;
revoke all on public.sys_l_tasks, public.sys_l_interactions, public.sys_l_decisions, public.sys_l_app_settings from public, anon, authenticated;

-- ---------- 0.5 an older install of the system on this database ----------
create temp table sys__expected on commit drop as select $sysexp${"columns": [{"c": "email", "t": "sys_admins", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "added_by", "t": "sys_admins", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "added_at", "t": "sys_admins", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_ai_jobs", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "email", "t": "sys_ai_jobs", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "kind", "t": "sys_ai_jobs", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "hint", "t": "sys_ai_jobs", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "model", "t": "sys_ai_jobs", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "status", "t": "sys_ai_jobs", "nn": true, "def": "'pending'::text", "idn": "", "type": "text"}, {"c": "request_id", "t": "sys_ai_jobs", "nn": false, "def": null, "idn": "", "type": "bigint"}, {"c": "bytes", "t": "sys_ai_jobs", "nn": false, "def": null, "idn": "", "type": "integer"}, {"c": "result", "t": "sys_ai_jobs", "nn": false, "def": null, "idn": "", "type": "jsonb"}, {"c": "error", "t": "sys_ai_jobs", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_ai_jobs", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "finished_at", "t": "sys_ai_jobs", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "job_id", "t": "sys_ai_sends", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "contents", "t": "sys_ai_sends", "nn": true, "def": null, "idn": "", "type": "jsonb"}, {"c": "models", "t": "sys_ai_sends", "nn": true, "def": null, "idn": "", "type": "text[]"}, {"c": "thinking", "t": "sys_ai_sends", "nn": true, "def": "true", "idn": "", "type": "boolean"}, {"c": "attempt", "t": "sys_ai_sends", "nn": true, "def": "1", "idn": "", "type": "integer"}, {"c": "sent_at", "t": "sys_ai_sends", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_audit", "nn": true, "def": null, "idn": "a", "type": "bigint"}, {"c": "at", "t": "sys_audit", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "actor", "t": "sys_audit", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "action", "t": "sys_audit", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "company", "t": "sys_audit", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "target", "t": "sys_audit", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "details", "t": "sys_audit", "nn": false, "def": null, "idn": "", "type": "jsonb"}, {"c": "id", "t": "sys_balance_log", "nn": true, "def": null, "idn": "a", "type": "bigint"}, {"c": "balance_id", "t": "sys_balance_log", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "account", "t": "sys_balance_log", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "amount", "t": "sys_balance_log", "nn": false, "def": null, "idn": "", "type": "numeric"}, {"c": "as_of", "t": "sys_balance_log", "nn": false, "def": null, "idn": "", "type": "date"}, {"c": "source", "t": "sys_balance_log", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "by_email", "t": "sys_balance_log", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "at", "t": "sys_balance_log", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_balance_moves", "nn": true, "def": null, "idn": "a", "type": "bigint"}, {"c": "balance_id", "t": "sys_balance_moves", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "amount", "t": "sys_balance_moves", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "note", "t": "sys_balance_moves", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "amount_after", "t": "sys_balance_moves", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "source", "t": "sys_balance_moves", "nn": true, "def": "'manual'::text", "idn": "", "type": "text"}, {"c": "ai_job", "t": "sys_balance_moves", "nn": false, "def": null, "idn": "", "type": "uuid"}, {"c": "by_email", "t": "sys_balance_moves", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "at", "t": "sys_balance_moves", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_balances", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "account", "t": "sys_balances", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "amount", "t": "sys_balances", "nn": false, "def": null, "idn": "", "type": "numeric"}, {"c": "as_of", "t": "sys_balances", "nn": false, "def": null, "idn": "", "type": "date"}, {"c": "source", "t": "sys_balances", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "updated_by", "t": "sys_balances", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "updated_at", "t": "sys_balances", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "sort_order", "t": "sys_balances", "nn": true, "def": "0", "idn": "", "type": "integer"}, {"c": "created_at", "t": "sys_balances", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_companies", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "name", "t": "sys_companies", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "is_main", "t": "sys_companies", "nn": true, "def": "false", "idn": "", "type": "boolean"}, {"c": "active", "t": "sys_companies", "nn": true, "def": "true", "idn": "", "type": "boolean"}, {"c": "created_at", "t": "sys_companies", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "key", "t": "sys_config", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "value", "t": "sys_config", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "count_id", "t": "sys_count_lines", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "item_id", "t": "sys_count_lines", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "expected", "t": "sys_count_lines", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "counted", "t": "sys_count_lines", "nn": false, "def": null, "idn": "", "type": "numeric"}, {"c": "id", "t": "sys_counts", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "company", "t": "sys_counts", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "warehouse_id", "t": "sys_counts", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "status", "t": "sys_counts", "nn": true, "def": "'draft'::text", "idn": "", "type": "text"}, {"c": "note", "t": "sys_counts", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_by", "t": "sys_counts", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_counts", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "posted_by", "t": "sys_counts", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "posted_at", "t": "sys_counts", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_import_lines", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "import_id", "t": "sys_import_lines", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "item_id", "t": "sys_import_lines", "nn": false, "def": null, "idn": "", "type": "uuid"}, {"c": "name", "t": "sys_import_lines", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "qty", "t": "sys_import_lines", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "unit_price", "t": "sys_import_lines", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "sort_order", "t": "sys_import_lines", "nn": true, "def": "0", "idn": "", "type": "integer"}, {"c": "id", "t": "sys_import_payments", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "import_id", "t": "sys_import_payments", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "amount_fx", "t": "sys_import_payments", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "amount_egp", "t": "sys_import_payments", "nn": false, "def": null, "idn": "", "type": "numeric"}, {"c": "paid_on", "t": "sys_import_payments", "nn": true, "def": "((now() AT TIME ZONE 'Africa/Cairo'::text))::date", "idn": "", "type": "date"}, {"c": "note", "t": "sys_import_payments", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "by_email", "t": "sys_import_payments", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_import_payments", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_imports", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "company", "t": "sys_imports", "nn": true, "def": "'tuya-suez'::text", "idn": "", "type": "text"}, {"c": "number", "t": "sys_imports", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "ref", "t": "sys_imports", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "supplier_name", "t": "sys_imports", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "currency", "t": "sys_imports", "nn": true, "def": "'RMB'::text", "idn": "", "type": "text"}, {"c": "order_date", "t": "sys_imports", "nn": true, "def": "((now() AT TIME ZONE 'Africa/Cairo'::text))::date", "idn": "", "type": "date"}, {"c": "stage", "t": "sys_imports", "nn": true, "def": "'ordered'::text", "idn": "", "type": "text"}, {"c": "supplier_shipping", "t": "sys_imports", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "egypt_shipping", "t": "sys_imports", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "customs", "t": "sys_imports", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "other_costs", "t": "sys_imports", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "notes", "t": "sys_imports", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "warehouse_id", "t": "sys_imports", "nn": false, "def": null, "idn": "", "type": "uuid"}, {"c": "received_at", "t": "sys_imports", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "received_by", "t": "sys_imports", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_by", "t": "sys_imports", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_imports", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "updated_at", "t": "sys_imports", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_inst_parts", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "installation_id", "t": "sys_inst_parts", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "item_id", "t": "sys_inst_parts", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "warehouse_id", "t": "sys_inst_parts", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "qty", "t": "sys_inst_parts", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "taken_by", "t": "sys_inst_parts", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "taken_at", "t": "sys_inst_parts", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "returned_by", "t": "sys_inst_parts", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "returned_at", "t": "sys_inst_parts", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_items", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "company", "t": "sys_items", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "code", "t": "sys_items", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "name", "t": "sys_items", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "category", "t": "sys_items", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "unit", "t": "sys_items", "nn": true, "def": "'قطعة'::text", "idn": "", "type": "text"}, {"c": "min_qty", "t": "sys_items", "nn": false, "def": null, "idn": "", "type": "numeric"}, {"c": "product_id", "t": "sys_items", "nn": false, "def": null, "idn": "", "type": "uuid"}, {"c": "legacy_id", "t": "sys_items", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "active", "t": "sys_items", "nn": true, "def": "true", "idn": "", "type": "boolean"}, {"c": "created_at", "t": "sys_items", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "updated_at", "t": "sys_items", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "unit_cost", "t": "sys_items", "nn": false, "def": null, "idn": "", "type": "numeric"}, {"c": "id", "t": "sys_l_app_settings", "nn": true, "def": null, "idn": "", "type": "integer"}, {"c": "free_price", "t": "sys_l_app_settings", "nn": true, "def": "false", "idn": "", "type": "boolean"}, {"c": "free_discount", "t": "sys_l_app_settings", "nn": true, "def": "false", "idn": "", "type": "boolean"}, {"c": "updated_at", "t": "sys_l_app_settings", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_l_decisions", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "created_at", "t": "sys_l_decisions", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "title", "t": "sys_l_decisions", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "status", "t": "sys_l_decisions", "nn": true, "def": "'pending'::text", "idn": "", "type": "text"}, {"c": "id", "t": "sys_l_interactions", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "created_at", "t": "sys_l_interactions", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "lead_id", "t": "sys_l_interactions", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "channel", "t": "sys_l_interactions", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "outcome", "t": "sys_l_interactions", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "note", "t": "sys_l_interactions", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "next_at", "t": "sys_l_interactions", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "done_by", "t": "sys_l_interactions", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "lost_reason", "t": "sys_l_interactions", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "id", "t": "sys_l_tasks", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "created_at", "t": "sys_l_tasks", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "lead_id", "t": "sys_l_tasks", "nn": false, "def": null, "idn": "", "type": "uuid"}, {"c": "type", "t": "sys_l_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "title", "t": "sys_l_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "instructions", "t": "sys_l_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "due_at", "t": "sys_l_tasks", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "assigned_to", "t": "sys_l_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "status", "t": "sys_l_tasks", "nn": true, "def": "'open'::text", "idn": "", "type": "text"}, {"c": "done_at", "t": "sys_l_tasks", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "done_by", "t": "sys_l_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "id", "t": "sys_moves", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "at", "t": "sys_moves", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "company", "t": "sys_moves", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "item_id", "t": "sys_moves", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "warehouse_id", "t": "sys_moves", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "kind", "t": "sys_moves", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "qty", "t": "sys_moves", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "qty_before", "t": "sys_moves", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "qty_after", "t": "sys_moves", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "ref", "t": "sys_moves", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "note", "t": "sys_moves", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "by_email", "t": "sys_moves", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "email", "t": "sys_names", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "name", "t": "sys_names", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "updated_by", "t": "sys_names", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "updated_at", "t": "sys_names", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_notes", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "email", "t": "sys_notes", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "title", "t": "sys_notes", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "body", "t": "sys_notes", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "image", "t": "sys_notes", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "ai_job", "t": "sys_notes", "nn": false, "def": null, "idn": "", "type": "uuid"}, {"c": "created_at", "t": "sys_notes", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_notifications", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "company", "t": "sys_notifications", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "email", "t": "sys_notifications", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "kind", "t": "sys_notifications", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "title", "t": "sys_notifications", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "body", "t": "sys_notifications", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "ref", "t": "sys_notifications", "nn": false, "def": null, "idn": "", "type": "jsonb"}, {"c": "created_at", "t": "sys_notifications", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "read_at", "t": "sys_notifications", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "company", "t": "sys_permissions", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "email", "t": "sys_permissions", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "module", "t": "sys_permissions", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "level", "t": "sys_permissions", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "granted_by", "t": "sys_permissions", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "granted_at", "t": "sys_permissions", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_purchase_docs", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "purchase_id", "t": "sys_purchase_docs", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "image", "t": "sys_purchase_docs", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "ai_job", "t": "sys_purchase_docs", "nn": false, "def": null, "idn": "", "type": "uuid"}, {"c": "created_by", "t": "sys_purchase_docs", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_purchase_docs", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_purchase_lines", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "purchase_id", "t": "sys_purchase_lines", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "item_id", "t": "sys_purchase_lines", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "name", "t": "sys_purchase_lines", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "qty", "t": "sys_purchase_lines", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "unit_price", "t": "sys_purchase_lines", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "line_total", "t": "sys_purchase_lines", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "sort_order", "t": "sys_purchase_lines", "nn": true, "def": "0", "idn": "", "type": "integer"}, {"c": "id", "t": "sys_purchases", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "company", "t": "sys_purchases", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "number", "t": "sys_purchases", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "supplier_id", "t": "sys_purchases", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "purchase_date", "t": "sys_purchases", "nn": true, "def": "((now() AT TIME ZONE 'Africa/Cairo'::text))::date", "idn": "", "type": "date"}, {"c": "invoice_ref", "t": "sys_purchases", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "subtotal", "t": "sys_purchases", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "shipping", "t": "sys_purchases", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "total", "t": "sys_purchases", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "paid", "t": "sys_purchases", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "status", "t": "sys_purchases", "nn": true, "def": "'open'::text", "idn": "", "type": "text"}, {"c": "cancel_reason", "t": "sys_purchases", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "received_at", "t": "sys_purchases", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "received_by", "t": "sys_purchases", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "warehouse_id", "t": "sys_purchases", "nn": false, "def": null, "idn": "", "type": "uuid"}, {"c": "notes", "t": "sys_purchases", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_by", "t": "sys_purchases", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_purchases", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "updated_at", "t": "sys_purchases", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_push_subs", "nn": true, "def": null, "idn": "a", "type": "bigint"}, {"c": "email", "t": "sys_push_subs", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "endpoint", "t": "sys_push_subs", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "p256dh", "t": "sys_push_subs", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "auth", "t": "sys_push_subs", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_push_subs", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_sale_deliveries", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "order_id", "t": "sys_sale_deliveries", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "item_id", "t": "sys_sale_deliveries", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "warehouse_id", "t": "sys_sale_deliveries", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "qty", "t": "sys_sale_deliveries", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "by_email", "t": "sys_sale_deliveries", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_sale_deliveries", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "returned_by", "t": "sys_sale_deliveries", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "returned_at", "t": "sys_sale_deliveries", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_sales_orders", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "company", "t": "sys_sales_orders", "nn": true, "def": "'tuya-suez'::text", "idn": "", "type": "text"}, {"c": "number", "t": "sys_sales_orders", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "quotation_id", "t": "sys_sales_orders", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "quote_number", "t": "sys_sales_orders", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "lead_id", "t": "sys_sales_orders", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "client_name", "t": "sys_sales_orders", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "client_phone", "t": "sys_sales_orders", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "items", "t": "sys_sales_orders", "nn": true, "def": "'[]'::jsonb", "idn": "", "type": "jsonb"}, {"c": "total", "t": "sys_sales_orders", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "paid", "t": "sys_sales_orders", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "status", "t": "sys_sales_orders", "nn": true, "def": "'open'::text", "idn": "", "type": "text"}, {"c": "cancel_reason", "t": "sys_sales_orders", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "notes", "t": "sys_sales_orders", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_by", "t": "sys_sales_orders", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_sales_orders", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "updated_at", "t": "sys_sales_orders", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_sales_payments", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "order_id", "t": "sys_sales_payments", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "amount", "t": "sys_sales_payments", "nn": true, "def": null, "idn": "", "type": "numeric"}, {"c": "method", "t": "sys_sales_payments", "nn": true, "def": "'cash'::text", "idn": "", "type": "text"}, {"c": "paid_on", "t": "sys_sales_payments", "nn": true, "def": "((now() AT TIME ZONE 'Africa/Cairo'::text))::date", "idn": "", "type": "date"}, {"c": "note", "t": "sys_sales_payments", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "by_email", "t": "sys_sales_payments", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_sales_payments", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "item_id", "t": "sys_stock", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "warehouse_id", "t": "sys_stock", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "qty", "t": "sys_stock", "nn": true, "def": "0", "idn": "", "type": "numeric"}, {"c": "id", "t": "sys_suppliers", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "company", "t": "sys_suppliers", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "name", "t": "sys_suppliers", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "phone", "t": "sys_suppliers", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "notes", "t": "sys_suppliers", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "active", "t": "sys_suppliers", "nn": true, "def": "true", "idn": "", "type": "boolean"}, {"c": "created_by", "t": "sys_suppliers", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "created_at", "t": "sys_suppliers", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_task_comments", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "task_id", "t": "sys_task_comments", "nn": true, "def": null, "idn": "", "type": "uuid"}, {"c": "at", "t": "sys_task_comments", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "by_email", "t": "sys_task_comments", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "kind", "t": "sys_task_comments", "nn": true, "def": "'comment'::text", "idn": "", "type": "text"}, {"c": "body", "t": "sys_task_comments", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "id", "t": "sys_tasks", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "company", "t": "sys_tasks", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "title", "t": "sys_tasks", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "details", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "assignee", "t": "sys_tasks", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "assigned_by", "t": "sys_tasks", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "due_at", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "priority", "t": "sys_tasks", "nn": true, "def": "'normal'::text", "idn": "", "type": "text"}, {"c": "important", "t": "sys_tasks", "nn": true, "def": "false", "idn": "", "type": "boolean"}, {"c": "status", "t": "sys_tasks", "nn": true, "def": "'new'::text", "idn": "", "type": "text"}, {"c": "blocked_reason", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "proof_photo", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "done_by", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "done_at", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "approved_by", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "approved_at", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "overdue_notified_at", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "created_at", "t": "sys_tasks", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "updated_at", "t": "sys_tasks", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}, {"c": "seen_at", "t": "sys_tasks", "nn": false, "def": null, "idn": "", "type": "timestamp with time zone"}, {"c": "id", "t": "sys_warehouses", "nn": true, "def": "gen_random_uuid()", "idn": "", "type": "uuid"}, {"c": "company", "t": "sys_warehouses", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "name", "t": "sys_warehouses", "nn": true, "def": null, "idn": "", "type": "text"}, {"c": "location", "t": "sys_warehouses", "nn": false, "def": null, "idn": "", "type": "text"}, {"c": "active", "t": "sys_warehouses", "nn": true, "def": "true", "idn": "", "type": "boolean"}, {"c": "created_at", "t": "sys_warehouses", "nn": true, "def": "now()", "idn": "", "type": "timestamp with time zone"}], "indexes": [{"t": "sys_ai_jobs", "def": "CREATE INDEX sys_ai_jobs_created_idx ON public.sys_ai_jobs USING btree (created_at DESC)", "name": "sys_ai_jobs_created_idx"}, {"t": "sys_ai_jobs", "def": "CREATE INDEX sys_ai_jobs_email_idx ON public.sys_ai_jobs USING btree (email, created_at DESC)", "name": "sys_ai_jobs_email_idx"}, {"t": "sys_audit", "def": "CREATE INDEX sys_audit_actor_at_idx ON public.sys_audit USING btree (lower(actor), at DESC)", "name": "sys_audit_actor_at_idx"}, {"t": "sys_audit", "def": "CREATE INDEX sys_audit_at_idx ON public.sys_audit USING btree (at DESC)", "name": "sys_audit_at_idx"}, {"t": "sys_balance_log", "def": "CREATE INDEX sys_balance_log_at_idx ON public.sys_balance_log USING btree (at DESC)", "name": "sys_balance_log_at_idx"}, {"t": "sys_balance_moves", "def": "CREATE INDEX sys_balance_moves_at_idx ON public.sys_balance_moves USING btree (at DESC)", "name": "sys_balance_moves_at_idx"}, {"t": "sys_counts", "def": "CREATE INDEX sys_counts_company_idx ON public.sys_counts USING btree (company, created_at DESC)", "name": "sys_counts_company_idx"}, {"t": "sys_import_lines", "def": "CREATE INDEX sys_import_lines_import_idx ON public.sys_import_lines USING btree (import_id)", "name": "sys_import_lines_import_idx"}, {"t": "sys_import_payments", "def": "CREATE INDEX sys_import_payments_import_idx ON public.sys_import_payments USING btree (import_id)", "name": "sys_import_payments_import_idx"}, {"t": "sys_inst_parts", "def": "CREATE INDEX sys_inst_parts_inst_idx ON public.sys_inst_parts USING btree (installation_id)", "name": "sys_inst_parts_inst_idx"}, {"t": "sys_items", "def": "CREATE UNIQUE INDEX sys_items_company_code_key ON public.sys_items USING btree (company, code) WHERE (code IS NOT NULL)", "name": "sys_items_company_code_key"}, {"t": "sys_items", "def": "CREATE INDEX sys_items_company_idx ON public.sys_items USING btree (company)", "name": "sys_items_company_idx"}, {"t": "sys_items", "def": "CREATE UNIQUE INDEX sys_items_legacy_key ON public.sys_items USING btree (legacy_id) WHERE (legacy_id IS NOT NULL)", "name": "sys_items_legacy_key"}, {"t": "sys_l_interactions", "def": "CREATE INDEX sys_l_interactions_lead_idx ON public.sys_l_interactions USING btree (lead_id, created_at DESC)", "name": "sys_l_interactions_lead_idx"}, {"t": "sys_l_tasks", "def": "CREATE INDEX sys_l_tasks_lead_idx ON public.sys_l_tasks USING btree (lead_id)", "name": "sys_l_tasks_lead_idx"}, {"t": "sys_l_tasks", "def": "CREATE INDEX sys_l_tasks_open_idx ON public.sys_l_tasks USING btree (due_at) WHERE (status = 'open'::text)", "name": "sys_l_tasks_open_idx"}, {"t": "sys_moves", "def": "CREATE INDEX sys_moves_company_at_idx ON public.sys_moves USING btree (company, at DESC)", "name": "sys_moves_company_at_idx"}, {"t": "sys_moves", "def": "CREATE INDEX sys_moves_item_idx ON public.sys_moves USING btree (item_id, at DESC)", "name": "sys_moves_item_idx"}, {"t": "sys_notes", "def": "CREATE INDEX sys_notes_email_idx ON public.sys_notes USING btree (email, created_at DESC)", "name": "sys_notes_email_idx"}, {"t": "sys_notifications", "def": "CREATE INDEX sys_notifications_email_idx ON public.sys_notifications USING btree (email, created_at DESC)", "name": "sys_notifications_email_idx"}, {"t": "sys_permissions", "def": "CREATE INDEX sys_permissions_email_idx ON public.sys_permissions USING btree (email)", "name": "sys_permissions_email_idx"}, {"t": "sys_purchase_docs", "def": "CREATE INDEX sys_purchase_docs_purchase_idx ON public.sys_purchase_docs USING btree (purchase_id)", "name": "sys_purchase_docs_purchase_idx"}, {"t": "sys_purchase_lines", "def": "CREATE INDEX sys_purchase_lines_item_idx ON public.sys_purchase_lines USING btree (item_id)", "name": "sys_purchase_lines_item_idx"}, {"t": "sys_purchase_lines", "def": "CREATE INDEX sys_purchase_lines_purchase_idx ON public.sys_purchase_lines USING btree (purchase_id)", "name": "sys_purchase_lines_purchase_idx"}, {"t": "sys_purchases", "def": "CREATE INDEX sys_purchases_company_idx ON public.sys_purchases USING btree (company, purchase_date DESC)", "name": "sys_purchases_company_idx"}, {"t": "sys_purchases", "def": "CREATE INDEX sys_purchases_supplier_idx ON public.sys_purchases USING btree (supplier_id)", "name": "sys_purchases_supplier_idx"}, {"t": "sys_push_subs", "def": "CREATE INDEX sys_push_subs_email_idx ON public.sys_push_subs USING btree (email)", "name": "sys_push_subs_email_idx"}, {"t": "sys_sale_deliveries", "def": "CREATE INDEX sys_sale_deliveries_order_idx ON public.sys_sale_deliveries USING btree (order_id)", "name": "sys_sale_deliveries_order_idx"}, {"t": "sys_sales_orders", "def": "CREATE INDEX sys_sales_orders_created_idx ON public.sys_sales_orders USING btree (created_at DESC)", "name": "sys_sales_orders_created_idx"}, {"t": "sys_sales_orders", "def": "CREATE INDEX sys_sales_orders_lead_idx ON public.sys_sales_orders USING btree (lead_id)", "name": "sys_sales_orders_lead_idx"}, {"t": "sys_sales_payments", "def": "CREATE INDEX sys_sales_payments_order_idx ON public.sys_sales_payments USING btree (order_id, created_at)", "name": "sys_sales_payments_order_idx"}, {"t": "sys_stock", "def": "CREATE INDEX sys_stock_wh_idx ON public.sys_stock USING btree (warehouse_id)", "name": "sys_stock_wh_idx"}, {"t": "sys_suppliers", "def": "CREATE UNIQUE INDEX sys_suppliers_company_name_key ON public.sys_suppliers USING btree (company, lower(btrim(name)))", "name": "sys_suppliers_company_name_key"}, {"t": "sys_task_comments", "def": "CREATE INDEX sys_task_comments_task_idx ON public.sys_task_comments USING btree (task_id, at)", "name": "sys_task_comments_task_idx"}, {"t": "sys_tasks", "def": "CREATE INDEX sys_tasks_assigned_by_idx ON public.sys_tasks USING btree (assigned_by, status)", "name": "sys_tasks_assigned_by_idx"}, {"t": "sys_tasks", "def": "CREATE INDEX sys_tasks_assignee_idx ON public.sys_tasks USING btree (assignee, status, due_at)", "name": "sys_tasks_assignee_idx"}, {"t": "sys_tasks", "def": "CREATE INDEX sys_tasks_company_idx ON public.sys_tasks USING btree (company, status, due_at)", "name": "sys_tasks_company_idx"}], "triggers": [{"t": "sys_admins", "name": "sys_notify_admin"}, {"t": "sys_counts", "name": "sys_notify_count"}, {"t": "sys_moves", "name": "sys_notify_move"}, {"t": "sys_permissions", "name": "sys_notify_perm"}, {"t": "sys_permissions", "name": "sys_notify_perm_upd"}, {"t": "sys_task_comments", "name": "sys_notify_task_comment"}, {"t": "sys_tasks", "name": "sys_notify_task_ins"}, {"t": "sys_tasks", "name": "sys_notify_task_upd"}], "functions": [{"nd": 1, "res": "TABLE(at timestamp with time zone, actor text, company text, module text, action text, summary text)", "name": "sys_activity_list", "ident": "p_limit integer"}, {"nd": 0, "res": "boolean", "name": "sys_ai_can", "ident": "p_kind text"}, {"nd": 0, "res": "json", "name": "sys_ai_capture", "ident": "p_mode text, p_target text, p_files jsonb"}, {"nd": 0, "res": "text", "name": "sys_ai_cfg", "ident": "p_key text, p_default text"}, {"nd": 0, "res": "jsonb", "name": "sys_ai_gen_config", "ident": "p_model text, p_thinking boolean"}, {"nd": 0, "res": "bigint", "name": "sys_ai_post", "ident": "p_model text, p_body jsonb, p_thinking boolean"}, {"nd": 0, "res": "text", "name": "sys_ai_prompt", "ident": "p_kind text, p_hint text, p_ctx jsonb"}, {"nd": 0, "res": "text", "name": "sys_ai_prompt2", "ident": "p_mode text, p_target text, p_allowed text[], p_ctx jsonb"}, {"nd": 0, "res": "json", "name": "sys_ai_result", "ident": "p_job uuid"}, {"nd": 1, "res": "json", "name": "sys_ai_start", "ident": "p_kind text, p_mime text, p_data text, p_hint text"}, {"nd": 0, "res": "boolean", "name": "sys_ai_target_ok", "ident": "p_target text"}, {"nd": 0, "res": "json", "name": "sys_ai_targets", "ident": ""}, {"nd": 0, "res": "json", "name": "sys_ai_usage", "ident": ""}, {"nd": 0, "res": "void", "name": "sys_apply_template", "ident": "p_company text, p_email text, p_template text"}, {"nd": 1, "res": "SETOF sys_audit", "name": "sys_audit_list", "ident": "p_limit integer"}, {"nd": 2, "res": "json", "name": "sys_balance_move_add", "ident": "p_balance uuid, p_amount numeric, p_note text, p_source text, p_ai_job uuid"}, {"nd": 2, "res": "uuid", "name": "sys_balance_save", "ident": "p_id uuid, p_account text, p_amount numeric, p_as_of date, p_source text"}, {"nd": 0, "res": "json", "name": "sys_balances_get", "ident": ""}, {"nd": 0, "res": "boolean", "name": "sys_can", "ident": "p_company text, p_module text, p_level text"}, {"nd": 0, "res": "text", "name": "sys_company_label", "ident": "p_company text"}, {"nd": 0, "res": "json", "name": "sys_count_get", "ident": "p_count uuid"}, {"nd": 0, "res": "json", "name": "sys_count_post", "ident": "p_count uuid"}, {"nd": 0, "res": "void", "name": "sys_count_set", "ident": "p_count uuid, p_item uuid, p_counted numeric"}, {"nd": 1, "res": "uuid", "name": "sys_count_start", "ident": "p_company text, p_warehouse uuid, p_note text"}, {"nd": 0, "res": "TABLE(id uuid, warehouse_id uuid, warehouse_name text, status text, note text, created_by text, created_at timestamp with time zone, posted_by text, posted_at timestamp with time zone, lines_total integer, lines_counted integer)", "name": "sys_counts_list", "ident": "p_company text"}, {"nd": 0, "res": "integer", "name": "sys_crm_assign", "ident": "p_ids text[], p_email text"}, {"nd": 0, "res": "text", "name": "sys_crm_digits", "ident": "p text"}, {"nd": 2, "res": "void", "name": "sys_crm_follow_up", "ident": "p_lead text, p_note text, p_status text, p_next date"}, {"nd": 0, "res": "void", "name": "sys_crm_interaction", "ident": "p_lead text, p jsonb"}, {"nd": 0, "res": "json", "name": "sys_crm_lead_get", "ident": "p_id text"}, {"nd": 0, "res": "text", "name": "sys_crm_lead_save", "ident": "p_id text, p_data jsonb"}, {"nd": 0, "res": "boolean", "name": "sys_crm_lead_visible", "ident": "p_created_by text, p_assigned_to text"}, {"nd": 3, "res": "json", "name": "sys_crm_leads", "ident": "p_q text, p_status text, p_scope text"}, {"nd": 0, "res": "integer", "name": "sys_crm_level", "ident": ""}, {"nd": 0, "res": "json", "name": "sys_crm_me", "ident": ""}, {"nd": 0, "res": "json", "name": "sys_crm_my_old_tasks", "ident": ""}, {"nd": 0, "res": "text", "name": "sys_crm_owner_email", "ident": "p_who text"}, {"nd": 0, "res": "TABLE(email text, name text, leads bigint, quotations bigint, follow_ups bigint, open_tasks bigint, has_account boolean)", "name": "sys_crm_ownership", "ident": ""}, {"nd": 0, "res": "TABLE(email text, name text)", "name": "sys_crm_people", "ident": ""}, {"nd": 0, "res": "json", "name": "sys_crm_products", "ident": ""}, {"nd": 1, "res": "text", "name": "sys_crm_quote_discount", "ident": "p_id text, p_action text, p_note text"}, {"nd": 0, "res": "json", "name": "sys_crm_quote_get", "ident": "p_id text"}, {"nd": 0, "res": "json", "name": "sys_crm_quote_save", "ident": "p_id text, p_lead text, p_head jsonb, p_items jsonb"}, {"nd": 0, "res": "text", "name": "sys_crm_quote_set_status", "ident": "p_id text, p_status text"}, {"nd": 2, "res": "json", "name": "sys_crm_quotes", "ident": "p_q text, p_status text"}, {"nd": 0, "res": "void", "name": "sys_crm_task_close", "ident": "p_task text, p_note text"}, {"nd": 0, "res": "jsonb", "name": "sys_crm_task_done", "ident": "p_task text, p jsonb"}, {"nd": 1, "res": "json", "name": "sys_crm_tasks", "ident": "p_who text"}, {"nd": 1, "res": "json", "name": "sys_dash", "ident": "p_who text"}, {"nd": 0, "res": "json", "name": "sys_dashboard", "ident": ""}, {"nd": 1, "res": "void", "name": "sys_decide", "ident": "p_id text, p_choice text, p_comment text"}, {"nd": 0, "res": "json", "name": "sys_decisions_list", "ident": ""}, {"nd": 0, "res": "boolean", "name": "sys_finance_can", "ident": ""}, {"nd": 0, "res": "text", "name": "sys_finance_viewer_set", "ident": "p_email text, p_on boolean"}, {"nd": 0, "res": "jsonb", "name": "sys_import_calc", "ident": "p_id uuid"}, {"nd": 0, "res": "boolean", "name": "sys_import_can", "ident": ""}, {"nd": 0, "res": "json", "name": "sys_import_get", "ident": "p_id uuid"}, {"nd": 0, "res": "json", "name": "sys_import_legacy", "ident": "p_company text"}, {"nd": 3, "res": "json", "name": "sys_import_pay", "ident": "p_id uuid, p_amount_fx numeric, p_amount_egp numeric, p_date date, p_note text"}, {"nd": 1, "res": "json", "name": "sys_import_receive", "ident": "p_id uuid, p_warehouse uuid"}, {"nd": 0, "res": "json", "name": "sys_import_save", "ident": "p_id uuid, p_head jsonb, p_lines jsonb"}, {"nd": 0, "res": "text", "name": "sys_import_stage", "ident": "p_id uuid, p_stage text"}, {"nd": 1, "res": "json", "name": "sys_imports_list", "ident": "p_filter text"}, {"nd": 0, "res": "json", "name": "sys_inst_get", "ident": "p_id text"}, {"nd": 0, "res": "void", "name": "sys_inst_item_return", "ident": "p_inst text, p_line text"}, {"nd": 0, "res": "void", "name": "sys_inst_item_take", "ident": "p_inst text, p_item text, p_qty numeric"}, {"nd": 2, "res": "json", "name": "sys_inst_list", "ident": "p_q text, p_status text"}, {"nd": 0, "res": "void", "name": "sys_inst_part_return", "ident": "p_part uuid"}, {"nd": 1, "res": "uuid", "name": "sys_inst_part_take", "ident": "p_inst text, p_item uuid, p_qty numeric, p_warehouse uuid"}, {"nd": 0, "res": "text", "name": "sys_inst_photo_add", "ident": "p_inst text, p_kind text, p_path text"}, {"nd": 0, "res": "text", "name": "sys_inst_photo_delete", "ident": "p_id text"}, {"nd": 0, "res": "text", "name": "sys_inst_save", "ident": "p_id text, p_data jsonb"}, {"nd": 0, "res": "boolean", "name": "sys_is_admin", "ident": ""}, {"nd": 0, "res": "void", "name": "sys_item_cost_set", "ident": "p_item uuid, p_cost numeric"}, {"nd": 1, "res": "json", "name": "sys_item_costs", "ident": "p_company text"}, {"nd": 0, "res": "uuid", "name": "sys_item_save", "ident": "p_company text, p_id uuid, p_code text, p_name text, p_category text, p_unit text, p_min_qty numeric"}, {"nd": 1, "res": "TABLE(id uuid, code text, name text, category text, unit text, min_qty numeric, total_qty numeric, wh_qty numeric, low boolean)", "name": "sys_items_list", "ident": "p_company text, p_warehouse uuid"}, {"nd": 0, "res": "boolean", "name": "sys_l_is_installation", "ident": "p_id text"}, {"nd": 0, "res": "trigger", "name": "sys_l_quotations_guard", "ident": ""}, {"nd": 0, "res": "void", "name": "sys_log", "ident": "p_action text, p_company text, p_target text, p_details jsonb"}, {"nd": 0, "res": "TABLE(id uuid, code text, name text, category text, unit text, min_qty numeric, total_qty numeric)", "name": "sys_low_stock", "ident": "p_company text"}, {"nd": 0, "res": "integer", "name": "sys_lvl", "ident": "p_company text, p_module text"}, {"nd": 0, "res": "json", "name": "sys_me", "ident": ""}, {"nd": 0, "res": "json", "name": "sys_money_overview", "ident": ""}, {"nd": 2, "res": "json", "name": "sys_move", "ident": "p_company text, p_item uuid, p_warehouse uuid, p_kind text, p_qty numeric, p_ref text, p_note text"}, {"nd": 2, "res": "TABLE(id uuid, at timestamp with time zone, item_id uuid, item_code text, item_name text, warehouse_id uuid, warehouse_name text, kind text, qty numeric, qty_before numeric, qty_after numeric, ref text, note text, by_email text)", "name": "sys_moves_list", "ident": "p_company text, p_item uuid, p_limit integer"}, {"nd": 0, "res": "text", "name": "sys_my_email", "ident": ""}, {"nd": 1, "res": "TABLE(id uuid, company text, company_name text, title text, details text, assignee text, assignee_name text, assigned_by text, assigned_by_name text, due_at timestamp with time zone, priority text, important boolean, status text, blocked_reason text, has_proof boolean, overdue boolean, comments integer, mine boolean, can_manage boolean, created_at timestamp with time zone, updated_at timestamp with time zone)", "name": "sys_my_tasks", "ident": "p_company text"}, {"nd": 0, "res": "text", "name": "sys_name_of", "ident": "p_email text"}, {"nd": 2, "res": "uuid", "name": "sys_note_save", "ident": "p_title text, p_body text, p_image text, p_ai_job uuid"}, {"nd": 1, "res": "json", "name": "sys_notes_list", "ident": "p_all boolean"}, {"nd": 1, "res": "TABLE(id uuid, company text, kind text, title text, body text, ref jsonb, created_at timestamp with time zone, read_at timestamp with time zone)", "name": "sys_notifications_list", "ident": "p_limit integer"}, {"nd": 1, "res": "integer", "name": "sys_notifications_read", "ident": "p_ids uuid[]"}, {"nd": 0, "res": "void", "name": "sys_notify", "ident": "p_company text, p_recipients text[], p_actor text, p_kind text, p_title text, p_body text, p_ref jsonb"}, {"nd": 0, "res": "TABLE(email text, name text, created_at timestamp with time zone, confirmed boolean)", "name": "sys_pending_signups", "ident": ""}, {"nd": 0, "res": "TABLE(email text, name text, is_admin boolean, perms jsonb)", "name": "sys_people", "ident": ""}, {"nd": 1, "res": "json", "name": "sys_person_activity", "ident": "p_email text, p_range text"}, {"nd": 1, "res": "TABLE(at timestamp with time zone, kind text, summary text, route text)", "name": "sys_person_feed", "ident": "p_email text, p_since timestamp with time zone, p_limit integer"}, {"nd": 0, "res": "json", "name": "sys_price_settings_get", "ident": ""}, {"nd": 2, "res": "json", "name": "sys_price_settings_set", "ident": "p_free_price boolean, p_free_discount boolean"}, {"nd": 0, "res": "text", "name": "sys_product_save", "ident": "p_id text, p_data jsonb"}, {"nd": 0, "res": "json", "name": "sys_products_admin", "ident": ""}, {"nd": 0, "res": "void", "name": "sys_purchase_cancel", "ident": "p_id uuid, p_reason text"}, {"nd": 1, "res": "uuid", "name": "sys_purchase_doc_add", "ident": "p_purchase uuid, p_image text, p_ai_job uuid"}, {"nd": 0, "res": "json", "name": "sys_purchase_docs", "ident": "p_purchase uuid"}, {"nd": 0, "res": "json", "name": "sys_purchase_get", "ident": "p_id uuid"}, {"nd": 1, "res": "json", "name": "sys_purchase_pay", "ident": "p_id uuid, p_amount numeric, p_note text"}, {"nd": 1, "res": "json", "name": "sys_purchase_receive", "ident": "p_id uuid, p_warehouse uuid"}, {"nd": 0, "res": "json", "name": "sys_purchase_refs", "ident": "p_company text"}, {"nd": 0, "res": "json", "name": "sys_purchase_save", "ident": "p_id uuid, p_company text, p_head jsonb, p_lines jsonb"}, {"nd": 2, "res": "json", "name": "sys_purchases_list", "ident": "p_company text, p_q text, p_filter text"}, {"nd": 0, "res": "void", "name": "sys_push_dispatch", "ident": "p_id uuid"}, {"nd": 0, "res": "text", "name": "sys_push_public_key", "ident": ""}, {"nd": 0, "res": "void", "name": "sys_push_subscribe", "ident": "p_endpoint text, p_p256dh text, p_auth text"}, {"nd": 0, "res": "void", "name": "sys_push_unsubscribe", "ident": "p_endpoint text"}, {"nd": 0, "res": "timestamp with time zone", "name": "sys_range_start", "ident": "p_range text"}, {"nd": 0, "res": "integer", "name": "sys_rank", "ident": "p_level text"}, {"nd": 0, "res": "text[]", "name": "sys_recipients", "ident": "p_company text, p_module text, p_level text"}, {"nd": 1, "res": "json", "name": "sys_relink", "ident": "p_new_email text, p_name text, p_old_email text"}, {"nd": 0, "res": "json", "name": "sys_relink_candidates", "ident": ""}, {"nd": 0, "res": "boolean", "name": "sys_sale_can_see", "ident": "p_created_by text, p_lead text"}, {"nd": 0, "res": "void", "name": "sys_sale_cancel", "ident": "p_id uuid, p_reason text"}, {"nd": 0, "res": "json", "name": "sys_sale_candidates", "ident": ""}, {"nd": 1, "res": "json", "name": "sys_sale_deliver", "ident": "p_id uuid, p_lines jsonb, p_warehouse uuid"}, {"nd": 0, "res": "void", "name": "sys_sale_deliver_return", "ident": "p_delivery uuid"}, {"nd": 1, "res": "json", "name": "sys_sale_from_quote", "ident": "p_quote text, p_notes text"}, {"nd": 0, "res": "json", "name": "sys_sale_get", "ident": "p_id uuid"}, {"nd": 0, "res": "json", "name": "sys_sale_of_quote", "ident": "p_quote text"}, {"nd": 3, "res": "json", "name": "sys_sale_pay", "ident": "p_id uuid, p_amount numeric, p_method text, p_date date, p_note text"}, {"nd": 2, "res": "json", "name": "sys_sales_list", "ident": "p_q text, p_filter text"}, {"nd": 0, "res": "void", "name": "sys_set_admin", "ident": "p_email text, p_on boolean"}, {"nd": 0, "res": "void", "name": "sys_set_permission", "ident": "p_company text, p_email text, p_module text, p_level text"}, {"nd": 0, "res": "text", "name": "sys_status_label", "ident": "p_status text"}, {"nd": 3, "res": "json", "name": "sys_stock_move", "ident": "p_company text, p_item uuid, p_warehouse uuid, p_kind text, p_qty numeric, p_ref text, p_note text, p_log boolean"}, {"nd": 1, "res": "json", "name": "sys_stock_overview", "ident": "p_company text"}, {"nd": 2, "res": "uuid", "name": "sys_supplier_save", "ident": "p_company text, p_id uuid, p_name text, p_phone text, p_notes text"}, {"nd": 0, "res": "json", "name": "sys_suppliers_list", "ident": "p_company text"}, {"nd": 1, "res": "text", "name": "sys_task_approve", "ident": "p_id uuid, p_ok boolean, p_note text"}, {"nd": 0, "res": "uuid", "name": "sys_task_comment", "ident": "p_id uuid, p_body text"}, {"nd": 0, "res": "json", "name": "sys_task_get", "ident": "p_id uuid"}, {"nd": 0, "res": "TABLE(email text, name text)", "name": "sys_task_people", "ident": "p_company text"}, {"nd": 0, "res": "text", "name": "sys_task_role", "ident": "p_id uuid"}, {"nd": 0, "res": "TABLE(id uuid, company text, company_name text, title text, details text, assignee text, assignee_name text, assigned_by text, assigned_by_name text, due_at timestamp with time zone, priority text, important boolean, status text, blocked_reason text, has_proof boolean, overdue boolean, comments integer, mine boolean, can_manage boolean, created_at timestamp with time zone, updated_at timestamp with time zone)", "name": "sys_task_rows", "ident": "p_company text, p_board boolean"}, {"nd": 2, "res": "uuid", "name": "sys_task_save", "ident": "p_id uuid, p_company text, p_title text, p_details text, p_assignee text, p_due_at timestamp with time zone, p_priority text, p_important boolean"}, {"nd": 0, "res": "void", "name": "sys_task_set_proof", "ident": "p_id uuid, p_photo text"}, {"nd": 1, "res": "text", "name": "sys_task_set_status", "ident": "p_id uuid, p_status text, p_reason text"}, {"nd": 1, "res": "TABLE(id uuid, company text, company_name text, title text, details text, assignee text, assignee_name text, assigned_by text, assigned_by_name text, due_at timestamp with time zone, priority text, important boolean, status text, blocked_reason text, has_proof boolean, overdue boolean, comments integer, mine boolean, can_manage boolean, created_at timestamp with time zone, updated_at timestamp with time zone)", "name": "sys_tasks_board", "ident": "p_company text"}, {"nd": 0, "res": "json", "name": "sys_tasks_overview", "ident": ""}, {"nd": 0, "res": "integer", "name": "sys_tasks_scan_overdue", "ident": ""}, {"nd": 1, "res": "json", "name": "sys_team_activity", "ident": "p_range text"}, {"nd": 0, "res": "void", "name": "sys_team_save", "ident": "p_email text, p_name text"}, {"nd": 1, "res": "json", "name": "sys_transfer", "ident": "p_company text, p_item uuid, p_from uuid, p_to uuid, p_qty numeric, p_note text"}, {"nd": 0, "res": "trigger", "name": "sys_trg_admin", "ident": ""}, {"nd": 0, "res": "trigger", "name": "sys_trg_count", "ident": ""}, {"nd": 0, "res": "trigger", "name": "sys_trg_move", "ident": ""}, {"nd": 0, "res": "trigger", "name": "sys_trg_perm", "ident": ""}, {"nd": 0, "res": "trigger", "name": "sys_trg_task", "ident": ""}, {"nd": 0, "res": "trigger", "name": "sys_trg_task_comment", "ident": ""}, {"nd": 0, "res": "boolean", "name": "sys_valid_module", "ident": "p_module text"}, {"nd": 1, "res": "uuid", "name": "sys_warehouse_save", "ident": "p_company text, p_id uuid, p_name text, p_location text, p_active boolean"}, {"nd": 0, "res": "TABLE(id uuid, name text, location text, active boolean, created_at timestamp with time zone)", "name": "sys_warehouses_list", "ident": "p_company text"}, {"nd": 0, "res": "uuid", "name": "sys_wh_pick", "ident": "p_company text, p_warehouse uuid"}], "constraints": [{"t": "sys_admins", "def": "PRIMARY KEY (email)", "ref": null, "name": "sys_admins_pkey", "type": "p"}, {"t": "sys_admins", "def": "CHECK ((email = lower(email)))", "ref": null, "name": "sys_admins_email_check", "type": "c"}, {"t": "sys_ai_jobs", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_ai_jobs_pkey", "type": "p"}, {"t": "sys_ai_jobs", "def": "CHECK ((kind = ANY (ARRAY['invoice'::text, 'voice'::text, 'photo'::text])))", "ref": null, "name": "sys_ai_jobs_kind_check", "type": "c"}, {"t": "sys_ai_jobs", "def": "CHECK ((status = ANY (ARRAY['pending'::text, 'done'::text, 'error'::text])))", "ref": null, "name": "sys_ai_jobs_status_check", "type": "c"}, {"t": "sys_ai_sends", "def": "PRIMARY KEY (job_id)", "ref": null, "name": "sys_ai_sends_pkey", "type": "p"}, {"t": "sys_ai_sends", "def": "FOREIGN KEY (job_id) REFERENCES sys_ai_jobs(id) ON DELETE CASCADE", "ref": "sys_ai_jobs", "name": "sys_ai_sends_job_id_fkey", "type": "f"}, {"t": "sys_audit", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_audit_pkey", "type": "p"}, {"t": "sys_balance_log", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_balance_log_pkey", "type": "p"}, {"t": "sys_balance_log", "def": "FOREIGN KEY (balance_id) REFERENCES sys_balances(id)", "ref": "sys_balances", "name": "sys_balance_log_balance_id_fkey", "type": "f"}, {"t": "sys_balance_moves", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_balance_moves_pkey", "type": "p"}, {"t": "sys_balance_moves", "def": "CHECK ((amount <> (0)::numeric))", "ref": null, "name": "sys_balance_moves_amount_check", "type": "c"}, {"t": "sys_balance_moves", "def": "CHECK ((btrim(note) <> ''::text))", "ref": null, "name": "sys_balance_moves_note_check", "type": "c"}, {"t": "sys_balance_moves", "def": "CHECK ((source = ANY (ARRAY['manual'::text, 'voice'::text, 'photo'::text])))", "ref": null, "name": "sys_balance_moves_source_check", "type": "c"}, {"t": "sys_balance_moves", "def": "FOREIGN KEY (ai_job) REFERENCES sys_ai_jobs(id)", "ref": "sys_ai_jobs", "name": "sys_balance_moves_ai_job_fkey", "type": "f"}, {"t": "sys_balance_moves", "def": "FOREIGN KEY (balance_id) REFERENCES sys_balances(id)", "ref": "sys_balances", "name": "sys_balance_moves_balance_id_fkey", "type": "f"}, {"t": "sys_balances", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_balances_pkey", "type": "p"}, {"t": "sys_balances", "def": "UNIQUE (account)", "ref": null, "name": "sys_balances_account_key", "type": "u"}, {"t": "sys_balances", "def": "CHECK ((btrim(account) <> ''::text))", "ref": null, "name": "sys_balances_account_check", "type": "c"}, {"t": "sys_companies", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_companies_pkey", "type": "p"}, {"t": "sys_companies", "def": "CHECK ((id ~ '^[a-z0-9-]{2,30}$'::text))", "ref": null, "name": "sys_companies_id_check", "type": "c"}, {"t": "sys_config", "def": "PRIMARY KEY (key)", "ref": null, "name": "sys_config_pkey", "type": "p"}, {"t": "sys_count_lines", "def": "PRIMARY KEY (count_id, item_id)", "ref": null, "name": "sys_count_lines_pkey", "type": "p"}, {"t": "sys_count_lines", "def": "CHECK (((counted IS NULL) OR (counted >= (0)::numeric)))", "ref": null, "name": "sys_count_lines_counted_check", "type": "c"}, {"t": "sys_count_lines", "def": "FOREIGN KEY (count_id) REFERENCES sys_counts(id) ON DELETE CASCADE", "ref": "sys_counts", "name": "sys_count_lines_count_id_fkey", "type": "f"}, {"t": "sys_count_lines", "def": "FOREIGN KEY (item_id) REFERENCES sys_items(id)", "ref": "sys_items", "name": "sys_count_lines_item_id_fkey", "type": "f"}, {"t": "sys_counts", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_counts_pkey", "type": "p"}, {"t": "sys_counts", "def": "CHECK ((status = ANY (ARRAY['draft'::text, 'posted'::text, 'cancelled'::text])))", "ref": null, "name": "sys_counts_status_check", "type": "c"}, {"t": "sys_counts", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_counts_company_fkey", "type": "f"}, {"t": "sys_counts", "def": "FOREIGN KEY (warehouse_id) REFERENCES sys_warehouses(id)", "ref": "sys_warehouses", "name": "sys_counts_warehouse_id_fkey", "type": "f"}, {"t": "sys_import_lines", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_import_lines_pkey", "type": "p"}, {"t": "sys_import_lines", "def": "CHECK ((btrim(name) <> ''::text))", "ref": null, "name": "sys_import_lines_name_check", "type": "c"}, {"t": "sys_import_lines", "def": "CHECK ((qty > (0)::numeric))", "ref": null, "name": "sys_import_lines_qty_check", "type": "c"}, {"t": "sys_import_lines", "def": "CHECK ((unit_price >= (0)::numeric))", "ref": null, "name": "sys_import_lines_unit_price_check", "type": "c"}, {"t": "sys_import_lines", "def": "FOREIGN KEY (import_id) REFERENCES sys_imports(id) ON DELETE CASCADE", "ref": "sys_imports", "name": "sys_import_lines_import_id_fkey", "type": "f"}, {"t": "sys_import_lines", "def": "FOREIGN KEY (item_id) REFERENCES sys_items(id)", "ref": "sys_items", "name": "sys_import_lines_item_id_fkey", "type": "f"}, {"t": "sys_import_payments", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_import_payments_pkey", "type": "p"}, {"t": "sys_import_payments", "def": "CHECK (((amount_egp IS NULL) OR (amount_egp >= (0)::numeric)))", "ref": null, "name": "sys_import_payments_amount_egp_check", "type": "c"}, {"t": "sys_import_payments", "def": "CHECK ((amount_fx <> (0)::numeric))", "ref": null, "name": "sys_import_payments_amount_fx_check", "type": "c"}, {"t": "sys_import_payments", "def": "FOREIGN KEY (import_id) REFERENCES sys_imports(id)", "ref": "sys_imports", "name": "sys_import_payments_import_id_fkey", "type": "f"}, {"t": "sys_imports", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_imports_pkey", "type": "p"}, {"t": "sys_imports", "def": "UNIQUE (number)", "ref": null, "name": "sys_imports_number_key", "type": "u"}, {"t": "sys_imports", "def": "UNIQUE (ref)", "ref": null, "name": "sys_imports_ref_key", "type": "u"}, {"t": "sys_imports", "def": "CHECK ((currency ~ '^[A-Z]{3}$'::text))", "ref": null, "name": "sys_imports_currency_check", "type": "c"}, {"t": "sys_imports", "def": "CHECK ((customs >= (0)::numeric))", "ref": null, "name": "sys_imports_customs_check", "type": "c"}, {"t": "sys_imports", "def": "CHECK ((egypt_shipping >= (0)::numeric))", "ref": null, "name": "sys_imports_egypt_shipping_check", "type": "c"}, {"t": "sys_imports", "def": "CHECK ((other_costs >= (0)::numeric))", "ref": null, "name": "sys_imports_other_costs_check", "type": "c"}, {"t": "sys_imports", "def": "CHECK ((stage = ANY (ARRAY['ordered'::text, 'partly_paid'::text, 'shipped'::text, 'customs'::text, 'arrived'::text, 'received'::text, 'cancelled'::text])))", "ref": null, "name": "sys_imports_stage_check", "type": "c"}, {"t": "sys_imports", "def": "CHECK ((supplier_shipping >= (0)::numeric))", "ref": null, "name": "sys_imports_supplier_shipping_check", "type": "c"}, {"t": "sys_imports", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_imports_company_fkey", "type": "f"}, {"t": "sys_imports", "def": "FOREIGN KEY (warehouse_id) REFERENCES sys_warehouses(id)", "ref": "sys_warehouses", "name": "sys_imports_warehouse_id_fkey", "type": "f"}, {"t": "sys_inst_parts", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_inst_parts_pkey", "type": "p"}, {"t": "sys_inst_parts", "def": "CHECK ((qty > (0)::numeric))", "ref": null, "name": "sys_inst_parts_qty_check", "type": "c"}, {"t": "sys_inst_parts", "def": "FOREIGN KEY (item_id) REFERENCES sys_items(id)", "ref": "sys_items", "name": "sys_inst_parts_item_id_fkey", "type": "f"}, {"t": "sys_inst_parts", "def": "FOREIGN KEY (warehouse_id) REFERENCES sys_warehouses(id)", "ref": "sys_warehouses", "name": "sys_inst_parts_warehouse_id_fkey", "type": "f"}, {"t": "sys_items", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_items_pkey", "type": "p"}, {"t": "sys_items", "def": "CHECK (((min_qty IS NULL) OR (min_qty >= (0)::numeric)))", "ref": null, "name": "sys_items_min_qty_check", "type": "c"}, {"t": "sys_items", "def": "CHECK ((btrim(name) <> ''::text))", "ref": null, "name": "sys_items_name_check", "type": "c"}, {"t": "sys_items", "def": "CHECK (((unit_cost IS NULL) OR (unit_cost >= (0)::numeric)))", "ref": null, "name": "sys_items_unit_cost_check", "type": "c"}, {"t": "sys_items", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_items_company_fkey", "type": "f"}, {"t": "sys_items", "def": "FOREIGN KEY (product_id) REFERENCES products(id) ON DELETE SET NULL", "ref": "products", "name": "sys_items_product_id_fkey", "type": "f"}, {"t": "sys_l_app_settings", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_l_app_settings_pkey", "type": "p"}, {"t": "sys_l_app_settings", "def": "CHECK ((id = 1))", "ref": null, "name": "sys_l_app_settings_id_check", "type": "c"}, {"t": "sys_l_decisions", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_l_decisions_pkey", "type": "p"}, {"t": "sys_l_interactions", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_l_interactions_pkey", "type": "p"}, {"t": "sys_l_interactions", "def": "FOREIGN KEY (lead_id) REFERENCES leads(id) ON DELETE CASCADE", "ref": "leads", "name": "sys_l_interactions_lead_id_fkey", "type": "f"}, {"t": "sys_l_tasks", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_l_tasks_pkey", "type": "p"}, {"t": "sys_l_tasks", "def": "FOREIGN KEY (lead_id) REFERENCES leads(id) ON DELETE CASCADE", "ref": "leads", "name": "sys_l_tasks_lead_id_fkey", "type": "f"}, {"t": "sys_moves", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_moves_pkey", "type": "p"}, {"t": "sys_moves", "def": "CHECK ((((kind = 'adjust'::text) AND (qty <> (0)::numeric)) OR ((kind <> 'adjust'::text) AND (qty > (0)::numeric))))", "ref": null, "name": "sys_moves_check", "type": "c"}, {"t": "sys_moves", "def": "CHECK ((kind = ANY (ARRAY['in'::text, 'out'::text, 'adjust'::text, 'transfer_out'::text, 'transfer_in'::text])))", "ref": null, "name": "sys_moves_kind_check", "type": "c"}, {"t": "sys_moves", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_moves_company_fkey", "type": "f"}, {"t": "sys_moves", "def": "FOREIGN KEY (item_id) REFERENCES sys_items(id)", "ref": "sys_items", "name": "sys_moves_item_id_fkey", "type": "f"}, {"t": "sys_moves", "def": "FOREIGN KEY (warehouse_id) REFERENCES sys_warehouses(id)", "ref": "sys_warehouses", "name": "sys_moves_warehouse_id_fkey", "type": "f"}, {"t": "sys_names", "def": "PRIMARY KEY (email)", "ref": null, "name": "sys_names_pkey", "type": "p"}, {"t": "sys_names", "def": "CHECK ((email = lower(email)))", "ref": null, "name": "sys_names_email_check", "type": "c"}, {"t": "sys_names", "def": "CHECK ((btrim(name) <> ''::text))", "ref": null, "name": "sys_names_name_check", "type": "c"}, {"t": "sys_notes", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_notes_pkey", "type": "p"}, {"t": "sys_notes", "def": "CHECK (((btrim(body) <> ''::text) AND (length(body) <= 8000)))", "ref": null, "name": "sys_notes_body_check", "type": "c"}, {"t": "sys_notes", "def": "CHECK (((image IS NULL) OR ((image ~~ 'data:image/%'::text) AND (length(image) <= 2000000))))", "ref": null, "name": "sys_notes_image_check", "type": "c"}, {"t": "sys_notes", "def": "FOREIGN KEY (ai_job) REFERENCES sys_ai_jobs(id)", "ref": "sys_ai_jobs", "name": "sys_notes_ai_job_fkey", "type": "f"}, {"t": "sys_notifications", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_notifications_pkey", "type": "p"}, {"t": "sys_notifications", "def": "CHECK ((email = lower(email)))", "ref": null, "name": "sys_notifications_email_check", "type": "c"}, {"t": "sys_notifications", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_notifications_company_fkey", "type": "f"}, {"t": "sys_permissions", "def": "PRIMARY KEY (company, email, module)", "ref": null, "name": "sys_permissions_pkey", "type": "p"}, {"t": "sys_permissions", "def": "CHECK ((email = lower(email)))", "ref": null, "name": "sys_permissions_email_check", "type": "c"}, {"t": "sys_permissions", "def": "CHECK ((level = ANY (ARRAY['view'::text, 'edit'::text, 'approve'::text])))", "ref": null, "name": "sys_permissions_level_check", "type": "c"}, {"t": "sys_permissions", "def": "CHECK ((module = ANY (ARRAY['users'::text, 'tasks'::text, 'inventory'::text, 'sales'::text, 'purchasing'::text, 'accounts'::text, 'projects'::text, 'hr'::text, 'reports'::text, 'installs'::text])))", "ref": null, "name": "sys_permissions_module_check", "type": "c"}, {"t": "sys_permissions", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_permissions_company_fkey", "type": "f"}, {"t": "sys_purchase_docs", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_purchase_docs_pkey", "type": "p"}, {"t": "sys_purchase_docs", "def": "CHECK (((image ~~ 'data:image/%'::text) AND (length(image) <= 2000000)))", "ref": null, "name": "sys_purchase_docs_image_check", "type": "c"}, {"t": "sys_purchase_docs", "def": "FOREIGN KEY (ai_job) REFERENCES sys_ai_jobs(id)", "ref": "sys_ai_jobs", "name": "sys_purchase_docs_ai_job_fkey", "type": "f"}, {"t": "sys_purchase_docs", "def": "FOREIGN KEY (purchase_id) REFERENCES sys_purchases(id)", "ref": "sys_purchases", "name": "sys_purchase_docs_purchase_id_fkey", "type": "f"}, {"t": "sys_purchase_lines", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_purchase_lines_pkey", "type": "p"}, {"t": "sys_purchase_lines", "def": "CHECK ((qty > (0)::numeric))", "ref": null, "name": "sys_purchase_lines_qty_check", "type": "c"}, {"t": "sys_purchase_lines", "def": "CHECK ((unit_price >= (0)::numeric))", "ref": null, "name": "sys_purchase_lines_unit_price_check", "type": "c"}, {"t": "sys_purchase_lines", "def": "FOREIGN KEY (item_id) REFERENCES sys_items(id)", "ref": "sys_items", "name": "sys_purchase_lines_item_id_fkey", "type": "f"}, {"t": "sys_purchase_lines", "def": "FOREIGN KEY (purchase_id) REFERENCES sys_purchases(id) ON DELETE CASCADE", "ref": "sys_purchases", "name": "sys_purchase_lines_purchase_id_fkey", "type": "f"}, {"t": "sys_purchases", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_purchases_pkey", "type": "p"}, {"t": "sys_purchases", "def": "UNIQUE (number)", "ref": null, "name": "sys_purchases_number_key", "type": "u"}, {"t": "sys_purchases", "def": "CHECK ((paid <= total))", "ref": null, "name": "sys_purchases_check", "type": "c"}, {"t": "sys_purchases", "def": "CHECK ((paid >= (0)::numeric))", "ref": null, "name": "sys_purchases_paid_check", "type": "c"}, {"t": "sys_purchases", "def": "CHECK ((shipping >= (0)::numeric))", "ref": null, "name": "sys_purchases_shipping_check", "type": "c"}, {"t": "sys_purchases", "def": "CHECK ((status = ANY (ARRAY['open'::text, 'cancelled'::text])))", "ref": null, "name": "sys_purchases_status_check", "type": "c"}, {"t": "sys_purchases", "def": "CHECK ((subtotal >= (0)::numeric))", "ref": null, "name": "sys_purchases_subtotal_check", "type": "c"}, {"t": "sys_purchases", "def": "CHECK ((total >= (0)::numeric))", "ref": null, "name": "sys_purchases_total_check", "type": "c"}, {"t": "sys_purchases", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_purchases_company_fkey", "type": "f"}, {"t": "sys_purchases", "def": "FOREIGN KEY (supplier_id) REFERENCES sys_suppliers(id)", "ref": "sys_suppliers", "name": "sys_purchases_supplier_id_fkey", "type": "f"}, {"t": "sys_purchases", "def": "FOREIGN KEY (warehouse_id) REFERENCES sys_warehouses(id)", "ref": "sys_warehouses", "name": "sys_purchases_warehouse_id_fkey", "type": "f"}, {"t": "sys_push_subs", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_push_subs_pkey", "type": "p"}, {"t": "sys_push_subs", "def": "UNIQUE (endpoint)", "ref": null, "name": "sys_push_subs_endpoint_key", "type": "u"}, {"t": "sys_push_subs", "def": "CHECK (((length(auth) >= 1) AND (length(auth) <= 512)))", "ref": null, "name": "sys_push_subs_auth_check", "type": "c"}, {"t": "sys_push_subs", "def": "CHECK ((email = lower(email)))", "ref": null, "name": "sys_push_subs_email_check", "type": "c"}, {"t": "sys_push_subs", "def": "CHECK (((endpoint ~~ 'https://%'::text) AND (length(endpoint) <= 2048)))", "ref": null, "name": "sys_push_subs_endpoint_check", "type": "c"}, {"t": "sys_push_subs", "def": "CHECK (((length(p256dh) >= 1) AND (length(p256dh) <= 512)))", "ref": null, "name": "sys_push_subs_p256dh_check", "type": "c"}, {"t": "sys_sale_deliveries", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_sale_deliveries_pkey", "type": "p"}, {"t": "sys_sale_deliveries", "def": "CHECK ((qty > (0)::numeric))", "ref": null, "name": "sys_sale_deliveries_qty_check", "type": "c"}, {"t": "sys_sale_deliveries", "def": "FOREIGN KEY (item_id) REFERENCES sys_items(id)", "ref": "sys_items", "name": "sys_sale_deliveries_item_id_fkey", "type": "f"}, {"t": "sys_sale_deliveries", "def": "FOREIGN KEY (order_id) REFERENCES sys_sales_orders(id)", "ref": "sys_sales_orders", "name": "sys_sale_deliveries_order_id_fkey", "type": "f"}, {"t": "sys_sale_deliveries", "def": "FOREIGN KEY (warehouse_id) REFERENCES sys_warehouses(id)", "ref": "sys_warehouses", "name": "sys_sale_deliveries_warehouse_id_fkey", "type": "f"}, {"t": "sys_sales_orders", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_sales_orders_pkey", "type": "p"}, {"t": "sys_sales_orders", "def": "UNIQUE (number)", "ref": null, "name": "sys_sales_orders_number_key", "type": "u"}, {"t": "sys_sales_orders", "def": "UNIQUE (quotation_id)", "ref": null, "name": "sys_sales_orders_quotation_id_key", "type": "u"}, {"t": "sys_sales_orders", "def": "CHECK ((paid <= total))", "ref": null, "name": "sys_sales_orders_check", "type": "c"}, {"t": "sys_sales_orders", "def": "CHECK ((paid >= (0)::numeric))", "ref": null, "name": "sys_sales_orders_paid_check", "type": "c"}, {"t": "sys_sales_orders", "def": "CHECK ((status = ANY (ARRAY['open'::text, 'paid'::text, 'cancelled'::text])))", "ref": null, "name": "sys_sales_orders_status_check", "type": "c"}, {"t": "sys_sales_orders", "def": "CHECK ((total >= (0)::numeric))", "ref": null, "name": "sys_sales_orders_total_check", "type": "c"}, {"t": "sys_sales_orders", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_sales_orders_company_fkey", "type": "f"}, {"t": "sys_sales_payments", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_sales_payments_pkey", "type": "p"}, {"t": "sys_sales_payments", "def": "CHECK ((amount <> (0)::numeric))", "ref": null, "name": "sys_sales_payments_amount_check", "type": "c"}, {"t": "sys_sales_payments", "def": "CHECK ((method = ANY (ARRAY['cash'::text, 'transfer'::text, 'instapay'::text, 'wallet'::text, 'cheque'::text, 'other'::text])))", "ref": null, "name": "sys_sales_payments_method_check", "type": "c"}, {"t": "sys_sales_payments", "def": "FOREIGN KEY (order_id) REFERENCES sys_sales_orders(id)", "ref": "sys_sales_orders", "name": "sys_sales_payments_order_id_fkey", "type": "f"}, {"t": "sys_stock", "def": "PRIMARY KEY (item_id, warehouse_id)", "ref": null, "name": "sys_stock_pkey", "type": "p"}, {"t": "sys_stock", "def": "CHECK ((qty >= (0)::numeric))", "ref": null, "name": "sys_stock_qty_check", "type": "c"}, {"t": "sys_stock", "def": "FOREIGN KEY (item_id) REFERENCES sys_items(id)", "ref": "sys_items", "name": "sys_stock_item_id_fkey", "type": "f"}, {"t": "sys_stock", "def": "FOREIGN KEY (warehouse_id) REFERENCES sys_warehouses(id)", "ref": "sys_warehouses", "name": "sys_stock_warehouse_id_fkey", "type": "f"}, {"t": "sys_suppliers", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_suppliers_pkey", "type": "p"}, {"t": "sys_suppliers", "def": "CHECK ((btrim(name) <> ''::text))", "ref": null, "name": "sys_suppliers_name_check", "type": "c"}, {"t": "sys_suppliers", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_suppliers_company_fkey", "type": "f"}, {"t": "sys_task_comments", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_task_comments_pkey", "type": "p"}, {"t": "sys_task_comments", "def": "CHECK (((btrim(body) <> ''::text) AND (length(body) <= 2000)))", "ref": null, "name": "sys_task_comments_body_check", "type": "c"}, {"t": "sys_task_comments", "def": "CHECK ((kind = ANY (ARRAY['comment'::text, 'status'::text, 'approval'::text])))", "ref": null, "name": "sys_task_comments_kind_check", "type": "c"}, {"t": "sys_task_comments", "def": "FOREIGN KEY (task_id) REFERENCES sys_tasks(id) ON DELETE CASCADE", "ref": "sys_tasks", "name": "sys_task_comments_task_id_fkey", "type": "f"}, {"t": "sys_tasks", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_tasks_pkey", "type": "p"}, {"t": "sys_tasks", "def": "CHECK ((assigned_by = lower(assigned_by)))", "ref": null, "name": "sys_tasks_assigned_by_check", "type": "c"}, {"t": "sys_tasks", "def": "CHECK ((assignee = lower(assignee)))", "ref": null, "name": "sys_tasks_assignee_check", "type": "c"}, {"t": "sys_tasks", "def": "CHECK (((status <> 'blocked'::text) OR (COALESCE(btrim(blocked_reason), ''::text) <> ''::text)))", "ref": null, "name": "sys_tasks_check", "type": "c"}, {"t": "sys_tasks", "def": "CHECK (((details IS NULL) OR (length(details) <= 4000)))", "ref": null, "name": "sys_tasks_details_check", "type": "c"}, {"t": "sys_tasks", "def": "CHECK ((priority = ANY (ARRAY['low'::text, 'normal'::text, 'high'::text, 'urgent'::text])))", "ref": null, "name": "sys_tasks_priority_check", "type": "c"}, {"t": "sys_tasks", "def": "CHECK (((proof_photo IS NULL) OR ((proof_photo ~~ 'data:image/%'::text) AND (length(proof_photo) <= 1500000))))", "ref": null, "name": "sys_tasks_proof_photo_check", "type": "c"}, {"t": "sys_tasks", "def": "CHECK ((status = ANY (ARRAY['new'::text, 'doing'::text, 'blocked'::text, 'review'::text, 'done'::text, 'cancelled'::text])))", "ref": null, "name": "sys_tasks_status_check", "type": "c"}, {"t": "sys_tasks", "def": "CHECK (((btrim(title) <> ''::text) AND (length(title) <= 200)))", "ref": null, "name": "sys_tasks_title_check", "type": "c"}, {"t": "sys_tasks", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_tasks_company_fkey", "type": "f"}, {"t": "sys_warehouses", "def": "PRIMARY KEY (id)", "ref": null, "name": "sys_warehouses_pkey", "type": "p"}, {"t": "sys_warehouses", "def": "UNIQUE (company, name)", "ref": null, "name": "sys_warehouses_company_name_key", "type": "u"}, {"t": "sys_warehouses", "def": "CHECK ((btrim(name) <> ''::text))", "ref": null, "name": "sys_warehouses_name_check", "type": "c"}, {"t": "sys_warehouses", "def": "FOREIGN KEY (company) REFERENCES sys_companies(id)", "ref": "sys_companies", "name": "sys_warehouses_company_fkey", "type": "f"}]}$sysexp$::jsonb as j;
-- Brings sys_* objects left by an OLDER install of this system (found on snrsfpprlynixotjipmo: 12 tables, 37 functions, not in any repo)
-- to the shape this script expects. Functions and constraints only are ever dropped — never a table, a column or a row.
--   * a sys_ function whose arguments / return type differ from this version (or that this version no longer has) is dropped,
--     with the triggers that call it; the script creates the current one right after
--   * a column missing from an existing sys_ table is added; a different type / default / not null is corrected
--   * a CHECK constraint this version does not have is dropped; missing constraints and changed indexes are (re)created
-- Runs twice: before the script body (lenient) and after it (strict: anything still different stops the script, nothing is changed).
do $reconcile$
declare
  e       jsonb := (select j from sys__expected);
  v_strict boolean := false;
  r record; t record; x jsonb; v_cur record; v_tbl text; v_n bigint; v_bad text := '';
begin
  if e = '{}'::jsonb then return; end if;

  -- ---- functions ----
  for r in select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) as ident, pg_get_function_result(p.oid) as res, p.pronargdefaults as nd
             from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'sys\_%' and p.prokind = 'f' loop
    if not exists (select 1 from jsonb_array_elements(e -> 'functions') f
                    where f ->> 'name' = r.proname and f ->> 'ident' = r.ident and f ->> 'res' = r.res and (f ->> 'nd')::int = r.nd) then
      if v_strict then raise warning 'sys function %(%) returns % is not part of this version', r.proname, r.ident, r.res; continue; end if;
      for t in select tg.tgname, tg.tgrelid::regclass::text as rel from pg_trigger tg where tg.tgfoid = r.oid and not tg.tgisinternal loop
        execute format('drop trigger %I on %s', t.tgname, t.rel);
      end loop;
      begin
        execute format('drop function public.%I(%s)', r.proname, r.ident);
        raise notice 'old install: dropped function %(%) returns % — recreated below', r.proname, r.ident, r.res;
      exception when dependent_objects_still_exist then   -- something (a policy, a view) uses it: left for CREATE OR REPLACE to decide
        raise notice 'old install: function %(%) is in use and was left in place', r.proname, r.ident;
      end;
    end if;
  end loop;
  if v_strict then
    for x in select * from jsonb_array_elements(e -> 'functions') loop
      if not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = x ->> 'name') then
        v_bad := v_bad || format(E'\n  missing function %s(%s)', x ->> 'name', x ->> 'ident');
      end if;
    end loop;
  end if;

  -- ---- columns ----
  for x in select * from jsonb_array_elements(e -> 'columns') loop
    v_tbl := x ->> 't';
    if to_regclass('public.' || quote_ident(v_tbl)) is null then
      if v_strict then v_bad := v_bad || E'\n  missing table ' || v_tbl; end if;
      continue;
    end if;
    select format_type(a.atttypid, a.atttypmod) as typ, a.attnotnull as nn, pg_get_expr(d.adbin, d.adrelid) as def, a.attidentity::text as idn into v_cur
      from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
     where a.attrelid = ('public.' || quote_ident(v_tbl))::regclass and a.attname = x ->> 'c' and not a.attisdropped;
    if not found then
      execute format('alter table public.%I add column %I %s%s%s%s', v_tbl, x ->> 'c', x ->> 'type',
        case when x ->> 'idn' = 'a' then ' generated always as identity' when x ->> 'idn' = 'd' then ' generated by default as identity' else '' end,
        case when x ->> 'def' is not null then ' default ' || (x ->> 'def') else '' end,
        case when (x ->> 'nn')::boolean then ' not null' else '' end);
      raise notice 'old install: added column %.%', v_tbl, x ->> 'c';
      continue;
    end if;
    if v_cur.typ <> x ->> 'type' then
      execute format('select count(*) from public.%I where %I is not null', v_tbl, x ->> 'c') into v_n;
      if v_n > 0 then
        v_bad := v_bad || format(E'\n  column %s.%s is %s (expected %s) and holds data', v_tbl, x ->> 'c', v_cur.typ, x ->> 'type');
        continue;
      end if;
      execute format('alter table public.%I alter column %I drop default', v_tbl, x ->> 'c');
      execute format('alter table public.%I alter column %I type %s using null', v_tbl, x ->> 'c', x ->> 'type');
      v_cur.def := null;
      raise notice 'old install: column %.% changed from % to % (it was empty)', v_tbl, x ->> 'c', v_cur.typ, x ->> 'type';
    end if;
    if x ->> 'idn' = '' and v_cur.def is distinct from (x ->> 'def') then
      if x ->> 'def' is null then execute format('alter table public.%I alter column %I drop default', v_tbl, x ->> 'c');
      else execute format('alter table public.%I alter column %I set default %s', v_tbl, x ->> 'c', x ->> 'def'); end if;
    end if;
    if (x ->> 'nn')::boolean and not v_cur.nn then
      execute format('alter table public.%I alter column %I set not null', v_tbl, x ->> 'c');
    elsif v_cur.nn and not (x ->> 'nn')::boolean then
      execute format('alter table public.%I alter column %I drop not null', v_tbl, x ->> 'c');
    end if;
  end loop;
  -- a column this version does not know must not block its inserts (the column and its values stay)
  for r in select c.relname, a.attname from pg_class c join pg_attribute a on a.attrelid = c.oid
            left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
            where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped and a.attnotnull
              and d.adbin is null and a.attidentity = ''
              and exists (select 1 from jsonb_array_elements(e -> 'columns') k where k ->> 't' = c.relname)
              and not exists (select 1 from jsonb_array_elements(e -> 'columns') k where k ->> 't' = c.relname and k ->> 'c' = a.attname)
              and not exists (select 1 from pg_constraint pk where pk.conrelid = c.oid and pk.contype = 'p' and a.attnum = any (pk.conkey)) loop
    execute format('alter table public.%I alter column %I drop not null', r.relname, r.attname);
    raise notice 'old install: %.% is not used by this version — made optional', r.relname, r.attname;
  end loop;

  -- ---- constraints ----
  for r in select c.relname, con.conname, pg_get_constraintdef(con.oid) as def from pg_constraint con join pg_class c on c.oid = con.conrelid
            where c.relnamespace = 'public'::regnamespace and con.contype = 'c'
              and exists (select 1 from jsonb_array_elements(e -> 'columns') k where k ->> 't' = c.relname)
              and not exists (select 1 from jsonb_array_elements(e -> 'constraints') k where k ->> 't' = c.relname and k ->> 'def' = pg_get_constraintdef(con.oid)) loop
    execute format('alter table public.%I drop constraint %I', r.relname, r.conname);
    raise notice 'old install: dropped check % on % (%)', r.conname, r.relname, r.def;
  end loop;
  for x in select * from jsonb_array_elements(e -> 'constraints') loop
    v_tbl := x ->> 't';
    if to_regclass('public.' || quote_ident(v_tbl)) is null then continue; end if;
    if exists (select 1 from pg_constraint con where con.conrelid = ('public.' || quote_ident(v_tbl))::regclass and pg_get_constraintdef(con.oid) = x ->> 'def') then continue; end if;
    if x ->> 'ref' is not null and to_regclass('public.' || quote_ident(x ->> 'ref')) is null then continue; end if;   -- its other table comes later
    -- another primary key than today's, and nothing points at it: the key (not the table, not the rows) is replaced
    if x ->> 'type' = 'p' then
      select con.conname into r from pg_constraint con where con.conrelid = ('public.' || quote_ident(v_tbl))::regclass and con.contype = 'p';
      if found and not exists (select 1 from pg_constraint fk where fk.contype = 'f' and fk.confrelid = ('public.' || quote_ident(v_tbl))::regclass) then
        execute format('alter table public.%I drop constraint %I', v_tbl, r.conname);
        raise notice 'old install: primary key of % replaced', v_tbl;
      end if;
    end if;
    if x ->> 'type' in ('p', 'u') and exists (select 1 from pg_constraint con where con.conrelid = ('public.' || quote_ident(v_tbl))::regclass and con.conname = x ->> 'name') then
      raise warning 'constraint % on % is not the expected % — left as it is', x ->> 'name', v_tbl, x ->> 'def'; continue;
    end if;
    execute format('alter table public.%I add constraint %I %s', v_tbl,
      case when exists (select 1 from pg_constraint con where con.conrelid = ('public.' || quote_ident(v_tbl))::regclass and con.conname = x ->> 'name')
           then left(x ->> 'name', 55) || '_v2' else x ->> 'name' end, x ->> 'def');
    raise notice 'old install: added constraint % on %', x ->> 'name', v_tbl;
  end loop;

  -- ---- indexes (the script creates them by name with IF NOT EXISTS: an old one with the same name and another shape must go first) ----
  for x in select * from jsonb_array_elements(e -> 'indexes') loop
    if to_regclass('public.' || quote_ident(x ->> 't')) is null then continue; end if;
    if to_regclass('public.' || quote_ident(x ->> 'name')) is not null
       and pg_get_indexdef(('public.' || quote_ident(x ->> 'name'))::regclass) <> x ->> 'def' then
      execute format('drop index public.%I', x ->> 'name');
      raise notice 'old install: index % rebuilt', x ->> 'name';
    end if;
    if v_strict and to_regclass('public.' || quote_ident(x ->> 'name')) is null then execute x ->> 'def'; end if;
  end loop;

  -- ---- triggers this version does not have (strict pass only: by then the current ones exist) ----
  if v_strict then
    for r in select tg.tgname, c.relname from pg_trigger tg join pg_class c on c.oid = tg.tgrelid
              where c.relnamespace = 'public'::regnamespace and not tg.tgisinternal
                and exists (select 1 from jsonb_array_elements(e -> 'columns') k where k ->> 't' = c.relname)
                and not exists (select 1 from jsonb_array_elements(e -> 'triggers') k where k ->> 't' = c.relname and k ->> 'name' = tg.tgname) loop
      execute format('drop trigger %I on public.%I', r.tgname, r.relname);
      raise notice 'old install: dropped old trigger % on %', r.tgname, r.relname;
    end loop;
  end if;

  if v_bad <> '' then raise exception 'STOP — the database does not match this version of the system (nothing was changed):%', v_bad; end if;
end $reconcile$;

-- #####################################################################################
-- ## from AIX migration 114_sys_users_inventory.sql
-- #####################################################################################
-- ---------- tables ----------
create table if not exists public.sys_companies (
  id         text primary key check (id ~ '^[a-z0-9-]{2,30}$'),
  name       text not null,
  is_main    boolean not null default false,
  active     boolean not null default true,
  created_at timestamptz not null default now()
);
insert into public.sys_companies (id, name, is_main) values
  ('tuya-suez', 'Tuya Suez', true)
on conflict do nothing;

create table if not exists public.sys_admins (
  email    text primary key check (email = lower(email)),
  added_by text,
  added_at timestamptz not null default now()
);

create table if not exists public.sys_permissions (
  company    text not null references public.sys_companies(id),
  email      text not null check (email = lower(email)),
  module     text not null check (module in ('users','tasks','inventory','sales','purchasing','accounts','projects','hr','reports')),
  level      text not null check (level in ('view','edit','approve')),
  granted_by text,
  granted_at timestamptz not null default now(),
  primary key (company, email, module)
);
create index if not exists sys_permissions_email_idx on public.sys_permissions (email);

create table if not exists public.sys_audit (
  id      bigint generated always as identity primary key,
  at      timestamptz not null default now(),
  actor   text,
  action  text not null,
  company text,
  target  text,
  details jsonb
);
create index if not exists sys_audit_at_idx on public.sys_audit (at desc);

create table if not exists public.sys_warehouses (
  id         uuid primary key default gen_random_uuid(),
  company    text not null references public.sys_companies(id),
  name       text not null check (btrim(name) <> ''),
  location   text,
  active     boolean not null default true,
  created_at timestamptz not null default now(),
  unique (company, name)
);

create table if not exists public.sys_items (
  id         uuid primary key default gen_random_uuid(),
  company    text not null references public.sys_companies(id),
  code       text,
  name       text not null check (btrim(name) <> ''),
  category   text,
  unit       text not null default 'قطعة',
  min_qty    numeric check (min_qty is null or min_qty >= 0),
  product_id uuid references public.products(id) on delete set null,
  legacy_id  text,   -- id of the row copied once from public.sys_l_inventory_items by sys_import_legacy
  active     boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create unique index if not exists sys_items_company_code_key on public.sys_items (company, code) where code is not null;
create unique index if not exists sys_items_legacy_key on public.sys_items (legacy_id) where legacy_id is not null;
create index if not exists sys_items_company_idx on public.sys_items (company);

create table if not exists public.sys_stock (
  item_id      uuid not null references public.sys_items(id),
  warehouse_id uuid not null references public.sys_warehouses(id),
  qty          numeric not null default 0 check (qty >= 0),
  primary key (item_id, warehouse_id)
);
create index if not exists sys_stock_wh_idx on public.sys_stock (warehouse_id);

create table if not exists public.sys_moves (
  id           uuid primary key default gen_random_uuid(),
  at           timestamptz not null default now(),
  company      text not null references public.sys_companies(id),
  item_id      uuid not null references public.sys_items(id),
  warehouse_id uuid not null references public.sys_warehouses(id),
  kind         text not null check (kind in ('in','out','adjust','transfer_out','transfer_in')),
  qty          numeric not null,   -- > 0, except 'adjust' which stores the signed delta (<> 0)
  qty_before   numeric not null,
  qty_after    numeric not null,
  ref          text,
  note         text,
  by_email     text,
  check ((kind = 'adjust' and qty <> 0) or (kind <> 'adjust' and qty > 0))
);
create index if not exists sys_moves_company_at_idx on public.sys_moves (company, at desc);
create index if not exists sys_moves_item_idx on public.sys_moves (item_id, at desc);

create table if not exists public.sys_counts (
  id           uuid primary key default gen_random_uuid(),
  company      text not null references public.sys_companies(id),
  warehouse_id uuid not null references public.sys_warehouses(id),
  status       text not null default 'draft' check (status in ('draft','posted','cancelled')),
  note         text,
  created_by   text,
  created_at   timestamptz not null default now(),
  posted_by    text,
  posted_at    timestamptz
);
create index if not exists sys_counts_company_idx on public.sys_counts (company, created_at desc);

create table if not exists public.sys_count_lines (
  count_id uuid not null references public.sys_counts(id) on delete cascade,
  item_id  uuid not null references public.sys_items(id),
  expected numeric not null,
  counted  numeric check (counted is null or counted >= 0),
  primary key (count_id, item_id)
);

alter table public.sys_companies   enable row level security;
alter table public.sys_admins      enable row level security;
alter table public.sys_permissions enable row level security;
alter table public.sys_audit       enable row level security;
alter table public.sys_warehouses  enable row level security;
alter table public.sys_items       enable row level security;
alter table public.sys_stock       enable row level security;
alter table public.sys_moves       enable row level security;
alter table public.sys_counts      enable row level security;
alter table public.sys_count_lines enable row level security;
revoke all on public.sys_companies, public.sys_admins, public.sys_permissions, public.sys_audit, public.sys_warehouses,
  public.sys_items, public.sys_stock, public.sys_moves, public.sys_counts, public.sys_count_lines
  from anon, authenticated;

-- seed: the owner is the only admin. Ayman: مش موجود (email unknown) — added later from the admin screen.
insert into public.sys_admins (email, added_by) values ('abdallahsad35@gmail.com', 'tuya-suez system install')
on conflict do nothing;

-- ---------- internal helpers (not callable by clients) ----------
create or replace function public.sys_my_email()
returns text language sql stable security definer set search_path = '' as $$
  select lower(coalesce(auth.jwt() ->> 'email', ''));
$$;
revoke execute on function public.sys_my_email() from public, anon, authenticated;

create or replace function public.sys_rank(p_level text)
returns int language sql immutable set search_path = '' as $$
  select case p_level when 'view' then 1 when 'edit' then 2 when 'approve' then 3 else 0 end;
$$;
revoke execute on function public.sys_rank(text) from public, anon, authenticated;

create or replace function public.sys_valid_module(p_module text)
returns boolean language sql immutable set search_path = '' as $$
  select coalesce(p_module in ('users','tasks','inventory','sales','purchasing','accounts','projects','hr','reports'), false);
$$;
revoke execute on function public.sys_valid_module(text) from public, anon, authenticated;

-- display name from the existing Tuya Suez team list (read only); falls back to the email's first part
create or replace function public.sys_name_of(p_email text)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select nullif(btrim(t.name::text), '') from public.sys_l_team_members t
      where lower(btrim(t.email::text)) = lower(btrim(p_email)) limit 1),
    split_part(coalesce(p_email, ''), '@', 1));
$$;
revoke execute on function public.sys_name_of(text) from public, anon, authenticated;

create or replace function public.sys_log(p_action text, p_company text, p_target text, p_details jsonb)
returns void language sql security definer set search_path = '' as $$
  insert into public.sys_audit (actor, action, company, target, details)
  values (public.sys_my_email(), p_action, p_company, p_target, p_details);
$$;
revoke execute on function public.sys_log(text, text, text, jsonb) from public, anon, authenticated;

-- ---------- identity (the page may call these) ----------
create or replace function public.sys_is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.sys_admins a where a.email = public.sys_my_email());
$$;
revoke execute on function public.sys_is_admin() from public, anon;
grant execute on function public.sys_is_admin() to authenticated;

create or replace function public.sys_can(p_company text, p_module text, p_level text)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare
  v_me   text := public.sys_my_email();
  v_need int  := public.sys_rank(p_level);
begin
  if v_me = '' or v_need = 0 then return false; end if;
  if not exists (select 1 from public.sys_companies c where c.id = p_company and c.active) then return false; end if;
  if not public.sys_valid_module(p_module) then return false; end if;
  if exists (select 1 from public.sys_admins a where a.email = v_me) then return true; end if;
  return exists (
    select 1 from public.sys_permissions p
    where p.company = p_company and p.email = v_me and p.module = p_module
      and public.sys_rank(p.level) >= v_need
  );
end;
$$;
revoke execute on function public.sys_can(text, text, text) from public, anon;
grant execute on function public.sys_can(text, text, text) to authenticated;

-- who am I: email, name, admin flag, companies (id+name) and my level per module per company
create or replace function public.sys_me()
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_admin boolean;
  v_comps json;
  v_perms jsonb;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  if v_admin then
    select coalesce(json_agg(json_build_object('id', c.id, 'name', c.name) order by c.is_main desc, c.name), '[]'::json)
      into v_comps from public.sys_companies c where c.active;
    select coalesce(jsonb_object_agg(c.id, (select jsonb_object_agg(m, 'approve')
             from unnest(array['users','tasks','inventory','sales','purchasing','accounts','projects','hr','reports']) as m)), '{}'::jsonb)
      into v_perms from public.sys_companies c where c.active;
  else
    select coalesce(json_agg(json_build_object('id', c.id, 'name', c.name) order by c.is_main desc, c.name), '[]'::json)
      into v_comps from public.sys_companies c
     where c.active and exists (select 1 from public.sys_permissions p where p.company = c.id and p.email = v_me);
    select coalesce(jsonb_object_agg(x.company, x.m), '{}'::jsonb) into v_perms
      from (select p.company, jsonb_object_agg(p.module, p.level) as m
              from public.sys_permissions p join public.sys_companies c on c.id = p.company and c.active
             where p.email = v_me group by p.company) x;
  end if;
  return json_build_object('email', v_me, 'name', public.sys_name_of(v_me), 'is_admin', v_admin,
                           'companies', v_comps, 'perms', v_perms);
end;
$$;
revoke execute on function public.sys_me() from public, anon;
grant execute on function public.sys_me() to authenticated;

-- ---------- admin (admin only, every change logged) ----------
create or replace function public.sys_people()
returns table (email text, name text, is_admin boolean, perms jsonb)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_emails text[];
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  select coalesce(array_agg(distinct x.e), '{}') into v_emails from (
    select lower(btrim(t.email::text)) as e from public.sys_l_team_members t
    union select p.email from public.sys_permissions p
    union select a.email from public.sys_admins a
  ) x where x.e is not null and x.e <> '';
  return query
    select e.addr, public.sys_name_of(e.addr),
           exists (select 1 from public.sys_admins a where a.email = e.addr),
           coalesce((select jsonb_object_agg(c.company, c.m)
                       from (select p.company, jsonb_object_agg(p.module, p.level) as m
                               from public.sys_permissions p where p.email = e.addr group by p.company) c),
                    '{}'::jsonb)
      from (select distinct u as addr from unnest(v_emails) as u where u <> '') e
     order by e.addr;
end;
$$;
revoke execute on function public.sys_people() from public, anon;
grant execute on function public.sys_people() to authenticated;

create or replace function public.sys_set_admin(p_email text, p_on boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
  v_me    text := public.sys_my_email();
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  if v_email = '' or position('@' in v_email) < 2 or length(v_email) > 254 then raise exception 'bad email'; end if;
  if p_on is null then raise exception 'bad flag'; end if;
  perform 1 from public.sys_admins a for update;   -- serialise admin changes (the last admin can't be removed concurrently)
  if p_on then
    insert into public.sys_admins (email, added_by) values (v_email, v_me) on conflict do nothing;
  else
    if v_email = v_me then raise exception 'cannot remove yourself'; end if;
    if (select count(*) from public.sys_admins) <= 1
       and exists (select 1 from public.sys_admins a where a.email = v_email) then
      raise exception 'cannot remove the last admin';
    end if;
    delete from public.sys_admins where email = v_email;
  end if;
  perform public.sys_log('admin.set', null, v_email, jsonb_build_object('on', p_on));
end;
$$;
revoke execute on function public.sys_set_admin(text, boolean) from public, anon;
grant execute on function public.sys_set_admin(text, boolean) to authenticated;

-- p_level = null removes the permission
create or replace function public.sys_set_permission(p_company text, p_email text, p_module text, p_level text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_email text := lower(btrim(coalesce(p_email, '')));
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  if not exists (select 1 from public.sys_companies c where c.id = p_company) then raise exception 'bad company'; end if;
  if not public.sys_valid_module(p_module) then raise exception 'bad module'; end if;
  if v_email = '' or position('@' in v_email) < 2 or length(v_email) > 254 then raise exception 'bad email'; end if;
  if p_level is not null and p_level not in ('view','edit','approve') then raise exception 'bad level'; end if;
  if p_level is null then
    delete from public.sys_permissions where company = p_company and email = v_email and module = p_module;
  else
    insert into public.sys_permissions (company, email, module, level, granted_by)
    values (p_company, v_email, p_module, p_level, public.sys_my_email())
    on conflict (company, email, module)
    do update set level = excluded.level, granted_by = excluded.granted_by, granted_at = now();
  end if;
  perform public.sys_log('permission.set', p_company, v_email, jsonb_build_object('module', p_module, 'level', p_level));
end;
$$;
revoke execute on function public.sys_set_permission(text, text, text, text) from public, anon;
grant execute on function public.sys_set_permission(text, text, text, text) to authenticated;

create or replace function public.sys_audit_list(p_limit int default 100)
returns setof public.sys_audit language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return query select * from public.sys_audit a
    order by a.at desc, a.id desc limit greatest(1, least(coalesce(p_limit, 100), 1000));
end;
$$;
revoke execute on function public.sys_audit_list(int) from public, anon;
grant execute on function public.sys_audit_list(int) to authenticated;

-- ---------- inventory: warehouses and items ----------
create or replace function public.sys_warehouses_list(p_company text)
returns table (id uuid, name text, location text, active boolean, created_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not public.sys_can(p_company, 'inventory', 'view') then raise exception 'not allowed'; end if;
  return query select w.id, w.name, w.location, w.active, w.created_at
    from public.sys_warehouses w where w.company = p_company order by w.name;
end;
$$;
revoke execute on function public.sys_warehouses_list(text) from public, anon;
grant execute on function public.sys_warehouses_list(text) to authenticated;

create or replace function public.sys_warehouse_save(p_company text, p_id uuid, p_name text, p_location text, p_active boolean default true)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id   uuid;
  v_name text := btrim(coalesce(p_name, ''));
begin
  if not public.sys_can(p_company, 'inventory', 'edit') then raise exception 'not allowed'; end if;
  if v_name = '' then raise exception 'name required'; end if;
  if p_id is null then
    insert into public.sys_warehouses (company, name, location, active)
    values (p_company, v_name, nullif(btrim(coalesce(p_location, '')), ''), coalesce(p_active, true))
    returning id into v_id;
  else
    update public.sys_warehouses
       set name = v_name, location = nullif(btrim(coalesce(p_location, '')), ''), active = coalesce(p_active, true)
     where id = p_id and company = p_company
    returning id into v_id;
    if v_id is null then raise exception 'warehouse not found in this company'; end if;
  end if;
  perform public.sys_log('warehouse.save', p_company, v_id::text,
    jsonb_build_object('name', v_name, 'location', p_location, 'active', coalesce(p_active, true), 'created', p_id is null));
  return v_id;
end;
$$;
revoke execute on function public.sys_warehouse_save(text, uuid, text, text, boolean) from public, anon;
grant execute on function public.sys_warehouse_save(text, uuid, text, text, boolean) to authenticated;

create or replace function public.sys_items_list(p_company text, p_warehouse uuid default null)
returns table (id uuid, code text, name text, category text, unit text, min_qty numeric,
               total_qty numeric, wh_qty numeric, low boolean)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not public.sys_can(p_company, 'inventory', 'view') then raise exception 'not allowed'; end if;
  if p_warehouse is not null and not exists
     (select 1 from public.sys_warehouses w where w.id = p_warehouse and w.company = p_company) then
    raise exception 'warehouse not found in this company';
  end if;
  return query
    select i.id, i.code, i.name, i.category, i.unit, i.min_qty,
           tt.t,
           case when p_warehouse is null then null::numeric
                else coalesce((select s.qty from public.sys_stock s where s.item_id = i.id and s.warehouse_id = p_warehouse), 0) end,
           (i.min_qty is not null and tt.t <= i.min_qty)
      from public.sys_items i
      cross join lateral (select coalesce(sum(s.qty), 0) as t from public.sys_stock s where s.item_id = i.id) tt
     where i.company = p_company and i.active
     order by i.name;
end;
$$;
revoke execute on function public.sys_items_list(text, uuid) from public, anon;
grant execute on function public.sys_items_list(text, uuid) to authenticated;

create or replace function public.sys_item_save(p_company text, p_id uuid, p_code text, p_name text, p_category text, p_unit text, p_min_qty numeric)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id   uuid;
  v_name text := btrim(coalesce(p_name, ''));
  v_code text := nullif(btrim(coalesce(p_code, '')), '');
  v_unit text := coalesce(nullif(btrim(coalesce(p_unit, '')), ''), 'قطعة');
begin
  if not public.sys_can(p_company, 'inventory', 'edit') then raise exception 'not allowed'; end if;
  if v_name = '' then raise exception 'name required'; end if;
  if p_min_qty is not null and p_min_qty < 0 then raise exception 'min_qty must be >= 0'; end if;
  if p_id is null then
    insert into public.sys_items (company, code, name, category, unit, min_qty)
    values (p_company, v_code, v_name, nullif(btrim(coalesce(p_category, '')), ''), v_unit, p_min_qty)
    returning id into v_id;
  else
    update public.sys_items
       set code = v_code, name = v_name, category = nullif(btrim(coalesce(p_category, '')), ''),
           unit = v_unit, min_qty = p_min_qty, updated_at = now()
     where id = p_id and company = p_company
    returning id into v_id;
    if v_id is null then raise exception 'item not found in this company'; end if;
  end if;
  perform public.sys_log('item.save', p_company, v_id::text,
    jsonb_build_object('code', v_code, 'name', v_name, 'unit', v_unit, 'min_qty', p_min_qty, 'created', p_id is null));
  return v_id;
end;
$$;
revoke execute on function public.sys_item_save(text, uuid, text, text, text, text, numeric) from public, anon;
grant execute on function public.sys_item_save(text, uuid, text, text, text, text, numeric) to authenticated;

-- ---------- inventory: moves and transfers (row locks: stock can never go negative) ----------
create or replace function public.sys_move(p_company text, p_item uuid, p_warehouse uuid, p_kind text, p_qty numeric,
                                           p_ref text default null, p_note text default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_before numeric;
  v_after  numeric;
  v_me     text := public.sys_my_email();
begin
  if not public.sys_can(p_company, 'inventory', 'edit') then raise exception 'not allowed'; end if;
  if p_kind is null or p_kind not in ('in','out') then raise exception 'kind must be in or out'; end if;
  if p_qty is null or p_qty <= 0 then raise exception 'qty must be > 0'; end if;
  if not exists (select 1 from public.sys_items i where i.id = p_item and i.company = p_company and i.active) then
    raise exception 'item not found in this company';
  end if;
  if not exists (select 1 from public.sys_warehouses w where w.id = p_warehouse and w.company = p_company and w.active) then
    raise exception 'warehouse not found in this company';
  end if;
  insert into public.sys_stock (item_id, warehouse_id, qty) values (p_item, p_warehouse, 0) on conflict do nothing;
  select s.qty into v_before from public.sys_stock s
   where s.item_id = p_item and s.warehouse_id = p_warehouse for update;
  v_after := case when p_kind = 'in' then v_before + p_qty else v_before - p_qty end;
  if v_after < 0 then raise exception 'insufficient stock: have %, need %', v_before, p_qty; end if;
  update public.sys_stock set qty = v_after where item_id = p_item and warehouse_id = p_warehouse;
  insert into public.sys_moves (company, item_id, warehouse_id, kind, qty, qty_before, qty_after, ref, note, by_email)
  values (p_company, p_item, p_warehouse, p_kind, p_qty, v_before, v_after, p_ref, p_note, v_me);
  perform public.sys_log('stock.' || p_kind, p_company, p_item::text,
    jsonb_build_object('warehouse', p_warehouse, 'qty', p_qty, 'before', v_before, 'after', v_after, 'ref', p_ref));
  return json_build_object('qty_before', v_before, 'qty_after', v_after);
end;
$$;
revoke execute on function public.sys_move(text, uuid, uuid, text, numeric, text, text) from public, anon;
grant execute on function public.sys_move(text, uuid, uuid, text, numeric, text, text) to authenticated;

create or replace function public.sys_transfer(p_company text, p_item uuid, p_from uuid, p_to uuid, p_qty numeric, p_note text default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_from_before numeric;
  v_to_before   numeric;
  v_me          text := public.sys_my_email();
begin
  if not public.sys_can(p_company, 'inventory', 'edit') then raise exception 'not allowed'; end if;
  if p_qty is null or p_qty <= 0 then raise exception 'qty must be > 0'; end if;
  if p_from is null or p_to is null or p_from = p_to then raise exception 'from and to must differ'; end if;
  if not exists (select 1 from public.sys_items i where i.id = p_item and i.company = p_company and i.active) then
    raise exception 'item not found in this company';
  end if;
  if (select count(*) from public.sys_warehouses w
       where w.id in (p_from, p_to) and w.company = p_company and w.active) <> 2 then
    raise exception 'warehouse not found in this company';
  end if;
  insert into public.sys_stock (item_id, warehouse_id, qty) values (p_item, p_from, 0) on conflict do nothing;
  insert into public.sys_stock (item_id, warehouse_id, qty) values (p_item, p_to, 0) on conflict do nothing;
  perform 1 from public.sys_stock s   -- lock both rows in a fixed order (no deadlock between opposite transfers)
   where s.item_id = p_item and s.warehouse_id in (p_from, p_to) order by s.warehouse_id for update;
  select s.qty into v_from_before from public.sys_stock s where s.item_id = p_item and s.warehouse_id = p_from;
  select s.qty into v_to_before   from public.sys_stock s where s.item_id = p_item and s.warehouse_id = p_to;
  if v_from_before < p_qty then raise exception 'insufficient stock: have %, need %', v_from_before, p_qty; end if;
  update public.sys_stock set qty = v_from_before - p_qty where item_id = p_item and warehouse_id = p_from;
  update public.sys_stock set qty = v_to_before + p_qty   where item_id = p_item and warehouse_id = p_to;
  insert into public.sys_moves (company, item_id, warehouse_id, kind, qty, qty_before, qty_after, ref, note, by_email)
  values (p_company, p_item, p_from, 'transfer_out', p_qty, v_from_before, v_from_before - p_qty, p_to::text, p_note, v_me),
         (p_company, p_item, p_to,   'transfer_in',  p_qty, v_to_before,   v_to_before + p_qty,   p_from::text, p_note, v_me);
  perform public.sys_log('stock.transfer', p_company, p_item::text,
    jsonb_build_object('from', p_from, 'to', p_to, 'qty', p_qty));
  return json_build_object('from_after', v_from_before - p_qty, 'to_after', v_to_before + p_qty);
end;
$$;
revoke execute on function public.sys_transfer(text, uuid, uuid, uuid, numeric, text) from public, anon;
grant execute on function public.sys_transfer(text, uuid, uuid, uuid, numeric, text) to authenticated;

create or replace function public.sys_moves_list(p_company text, p_item uuid default null, p_limit int default 200)
returns table (id uuid, at timestamptz, item_id uuid, item_code text, item_name text, warehouse_id uuid,
               warehouse_name text, kind text, qty numeric, qty_before numeric, qty_after numeric,
               ref text, note text, by_email text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not public.sys_can(p_company, 'inventory', 'view') then raise exception 'not allowed'; end if;
  return query
    select m.id, m.at, m.item_id, i.code, i.name, m.warehouse_id, w.name, m.kind, m.qty,
           m.qty_before, m.qty_after, m.ref, m.note, m.by_email
      from public.sys_moves m
      join public.sys_items i on i.id = m.item_id
      join public.sys_warehouses w on w.id = m.warehouse_id
     where m.company = p_company and (p_item is null or m.item_id = p_item)
     order by m.at desc, m.id
     limit greatest(1, least(coalesce(p_limit, 200), 1000));
end;
$$;
revoke execute on function public.sys_moves_list(text, uuid, int) from public, anon;
grant execute on function public.sys_moves_list(text, uuid, int) to authenticated;

create or replace function public.sys_low_stock(p_company text)
returns table (id uuid, code text, name text, category text, unit text, min_qty numeric, total_qty numeric)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not public.sys_can(p_company, 'inventory', 'view') then raise exception 'not allowed'; end if;
  return query
    select i.id, i.code, i.name, i.category, i.unit, i.min_qty, tt.t
      from public.sys_items i
      cross join lateral (select coalesce(sum(s.qty), 0) as t from public.sys_stock s where s.item_id = i.id) tt
     where i.company = p_company and i.active and i.min_qty is not null and tt.t <= i.min_qty
     order by i.name;
end;
$$;
revoke execute on function public.sys_low_stock(text) from public, anon;
grant execute on function public.sys_low_stock(text) to authenticated;

-- ---------- inventory: stock counts (الجرد) ----------
create or replace function public.sys_count_start(p_company text, p_warehouse uuid, p_note text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id uuid;
begin
  if not public.sys_can(p_company, 'inventory', 'edit') then raise exception 'not allowed'; end if;
  if not exists (select 1 from public.sys_warehouses w where w.id = p_warehouse and w.company = p_company and w.active) then
    raise exception 'warehouse not found in this company';
  end if;
  insert into public.sys_counts (company, warehouse_id, note, created_by)
  values (p_company, p_warehouse, p_note, public.sys_my_email())
  returning id into v_id;
  insert into public.sys_count_lines (count_id, item_id, expected)
  select v_id, i.id, coalesce(s.qty, 0)
    from public.sys_items i
    left join public.sys_stock s on s.item_id = i.id and s.warehouse_id = p_warehouse
   where i.company = p_company and i.active;
  perform public.sys_log('count.start', p_company, v_id::text, jsonb_build_object('warehouse', p_warehouse));
  return v_id;
end;
$$;
revoke execute on function public.sys_count_start(text, uuid, text) from public, anon;
grant execute on function public.sys_count_start(text, uuid, text) to authenticated;

create or replace function public.sys_count_set(p_count uuid, p_item uuid, p_counted numeric)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_company text;
  v_status  text;
begin
  select c.company into v_company from public.sys_counts c where c.id = p_count;
  if v_company is null or not public.sys_can(v_company, 'inventory', 'edit') then raise exception 'not allowed'; end if;
  if p_counted is not null and p_counted < 0 then raise exception 'counted must be >= 0'; end if;
  select c.status into v_status from public.sys_counts c where c.id = p_count for update;
  if v_status <> 'draft' then raise exception 'count is not a draft'; end if;
  update public.sys_count_lines set counted = p_counted where count_id = p_count and item_id = p_item;
  if not found then raise exception 'item is not part of this count'; end if;
end;
$$;
revoke execute on function public.sys_count_set(uuid, uuid, numeric) from public, anon;
grant execute on function public.sys_count_set(uuid, uuid, numeric) to authenticated;

create or replace function public.sys_count_get(p_count uuid)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_company text;
  v_out     json;
begin
  select c.company into v_company from public.sys_counts c where c.id = p_count;
  if v_company is null or not public.sys_can(v_company, 'inventory', 'view') then raise exception 'not allowed'; end if;
  select json_build_object(
           'id', c.id, 'company', c.company, 'warehouse_id', c.warehouse_id, 'warehouse_name', w.name,
           'status', c.status, 'note', c.note, 'created_by', c.created_by, 'created_at', c.created_at,
           'posted_by', c.posted_by, 'posted_at', c.posted_at,
           'lines', coalesce((
              select json_agg(json_build_object(
                       'item_id', l.item_id, 'code', i.code, 'name', i.name, 'unit', i.unit,
                       'expected', l.expected, 'counted', l.counted,
                       'diff', case when l.counted is null then null else l.counted - l.expected end)
                     order by i.name)
                from public.sys_count_lines l join public.sys_items i on i.id = l.item_id
               where l.count_id = c.id), '[]'::json))
    into v_out
    from public.sys_counts c join public.sys_warehouses w on w.id = c.warehouse_id
   where c.id = p_count;
  return v_out;
end;
$$;
revoke execute on function public.sys_count_get(uuid) from public, anon;
grant execute on function public.sys_count_get(uuid) to authenticated;

-- Posting (needs inventory 'approve') sets each counted line's stock to the counted figure.
-- Lines left empty (counted = null) are not touched.
create or replace function public.sys_count_post(p_count uuid)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_company  text;
  v_c        public.sys_counts;
  r          record;
  v_before   numeric;
  v_delta    numeric;
  v_lines    int := 0;
  v_adjusted int := 0;
  v_me       text := public.sys_my_email();
begin
  select c.company into v_company from public.sys_counts c where c.id = p_count;
  if v_company is null or not public.sys_can(v_company, 'inventory', 'approve') then raise exception 'not allowed'; end if;
  select * into v_c from public.sys_counts c where c.id = p_count for update;
  if v_c.status <> 'draft' then raise exception 'count is not a draft'; end if;
  for r in
    select l.item_id, l.counted from public.sys_count_lines l
     where l.count_id = p_count and l.counted is not null order by l.item_id
  loop
    v_lines := v_lines + 1;
    insert into public.sys_stock (item_id, warehouse_id, qty) values (r.item_id, v_c.warehouse_id, 0) on conflict do nothing;
    select s.qty into v_before from public.sys_stock s
     where s.item_id = r.item_id and s.warehouse_id = v_c.warehouse_id for update;
    v_delta := r.counted - v_before;
    if v_delta <> 0 then
      update public.sys_stock set qty = r.counted where item_id = r.item_id and warehouse_id = v_c.warehouse_id;
      insert into public.sys_moves (company, item_id, warehouse_id, kind, qty, qty_before, qty_after, ref, note, by_email)
      values (v_c.company, r.item_id, v_c.warehouse_id, 'adjust', v_delta, v_before, r.counted, 'count:' || p_count::text, v_c.note, v_me);
      v_adjusted := v_adjusted + 1;
    end if;
  end loop;
  update public.sys_counts set status = 'posted', posted_by = v_me, posted_at = now() where id = p_count;
  perform public.sys_log('count.post', v_c.company, p_count::text,
    jsonb_build_object('warehouse', v_c.warehouse_id, 'lines', v_lines, 'adjusted', v_adjusted));
  return json_build_object('status', 'posted', 'lines', v_lines, 'adjusted', v_adjusted);
end;
$$;
revoke execute on function public.sys_count_post(uuid) from public, anon;
grant execute on function public.sys_count_post(uuid) to authenticated;

create or replace function public.sys_counts_list(p_company text)
returns table (id uuid, warehouse_id uuid, warehouse_name text, status text, note text, created_by text,
               created_at timestamptz, posted_by text, posted_at timestamptz, lines_total int, lines_counted int)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not public.sys_can(p_company, 'inventory', 'view') then raise exception 'not allowed'; end if;
  return query
    select c.id, c.warehouse_id, w.name, c.status, c.note, c.created_by, c.created_at, c.posted_by, c.posted_at,
           (select count(*)::int from public.sys_count_lines l where l.count_id = c.id),
           (select count(*)::int from public.sys_count_lines l where l.count_id = c.id and l.counted is not null)
      from public.sys_counts c join public.sys_warehouses w on w.id = c.warehouse_id
     where c.company = p_company
     order by c.created_at desc
     limit 200;
end;
$$;
revoke execute on function public.sys_counts_list(text) from public, anon;
grant execute on function public.sys_counts_list(text) to authenticated;

-- ---------- optional: copy Tuya Suez's old inventory once (NOT called by this migration) ----------
-- Tuya Suez's public.sys_l_inventory_items has no company column (it is all Tuya Suez), so only p_company = 'tuya-suez' is accepted.
-- Each old row becomes a sys_item (legacy_id marks it, so a second run skips it); its quantity goes to
-- «المخزن الرئيسي» with an 'in' move (ref 'legacy-import'). Reads public.sys_l_inventory_items only; never changes it.
-- Note: spec (12 Nov) says old data does not enter the system — so this stays unused unless Abdallah decides otherwise.
create or replace function public.sys_import_legacy(p_company text)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_wh       uuid;
  v_item     uuid;
  r          record;
  v_imported int := 0;
  v_skipped  int := 0;
  v_me       text := public.sys_my_email();
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  if p_company is distinct from 'tuya-suez' then raise exception 'only tuya-suez has legacy inventory in this project'; end if;
  insert into public.sys_warehouses (company, name) values (p_company, 'المخزن الرئيسي') on conflict do nothing;
  select w.id into v_wh from public.sys_warehouses w where w.company = p_company and w.name = 'المخزن الرئيسي';
  select count(*) into v_skipped from public.sys_l_inventory_items ii
   where exists (select 1 from public.sys_items s where s.legacy_id = ii.id::text);
  for r in
    select ii.id::text as lid, ii.name::text as name, ii.category::text as category, ii.unit::text as unit,
           ii.min_qty::numeric as min_qty, ii.quantity::numeric as quantity
      from public.sys_l_inventory_items ii
     where not exists (select 1 from public.sys_items s where s.legacy_id = ii.id::text)
     order by ii.name
  loop
    insert into public.sys_items (company, name, category, unit, min_qty, legacy_id)
    values (p_company, coalesce(nullif(btrim(r.name), ''), 'بدون اسم'), r.category,
            coalesce(nullif(btrim(r.unit), ''), 'قطعة'),
            case when r.min_qty >= 0 then r.min_qty end, r.lid)
    returning id into v_item;
    if coalesce(r.quantity, 0) > 0 then
      insert into public.sys_stock (item_id, warehouse_id, qty) values (v_item, v_wh, r.quantity)
      on conflict (item_id, warehouse_id) do update set qty = excluded.qty;
      insert into public.sys_moves (company, item_id, warehouse_id, kind, qty, qty_before, qty_after, ref, note, by_email)
      values (p_company, v_item, v_wh, 'in', r.quantity, 0, r.quantity, 'legacy-import', 'copied from inventory_items', v_me);
    end if;
    v_imported := v_imported + 1;
  end loop;
  perform public.sys_log('legacy.import', p_company, v_wh::text,
    jsonb_build_object('imported', v_imported, 'already_imported', v_skipped));
  return json_build_object('imported', v_imported, 'already_imported', v_skipped, 'warehouse_id', v_wh);
end;
$$;
revoke execute on function public.sys_import_legacy(text) from public, anon;
grant execute on function public.sys_import_legacy(text) to authenticated;

-- #####################################################################################
-- ## from AIX migration 115_sys_notifications.sql
-- #####################################################################################
-- ---------- tables ----------
create table if not exists public.sys_push_subs (
  id         bigint generated always as identity primary key,
  email      text not null check (email = lower(email)),
  endpoint   text not null unique check (endpoint like 'https://%' and length(endpoint) <= 2048),
  p256dh     text not null check (length(p256dh) between 1 and 512),
  auth       text not null check (length(auth) between 1 and 512),
  created_at timestamptz not null default now()
);
create index if not exists sys_push_subs_email_idx on public.sys_push_subs (email);

create table if not exists public.sys_notifications (
  id         uuid primary key default gen_random_uuid(),
  company    text references public.sys_companies(id),
  email      text not null check (email = lower(email)),   -- the recipient
  kind       text not null,
  title      text not null,
  body       text,
  ref        jsonb,
  created_at timestamptz not null default now(),
  read_at    timestamptz
);
create index if not exists sys_notifications_email_idx on public.sys_notifications (email, created_at desc);

create table if not exists public.sys_config (
  key   text primary key,
  value text not null
);

alter table public.sys_push_subs     enable row level security;
alter table public.sys_notifications enable row level security;
alter table public.sys_config        enable row level security;
revoke all on public.sys_push_subs, public.sys_notifications, public.sys_config from anon, authenticated;

-- ---------- internal helpers ----------
create or replace function public.sys_company_label(p_company text)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select c.name from public.sys_companies c where c.id = p_company), p_company, '');
$$;
revoke execute on function public.sys_company_label(text) from public, anon, authenticated;

-- everyone with p_module >= p_level on p_company, plus all admins
create or replace function public.sys_recipients(p_company text, p_module text, p_level text)
returns text[] language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(distinct x.e), '{}') from (
    select a.email as e from public.sys_admins a
    union
    select p.email from public.sys_permissions p
     where p.company = p_company and p.module = p_module
       and public.sys_rank(p.level) >= public.sys_rank(p_level)
  ) x where x.e is not null and x.e <> '';
$$;
revoke execute on function public.sys_recipients(text, text, text) from public, anon, authenticated;

-- optional real push through pg_net: silently does nothing when pg_net / config / subscriptions are missing
create or replace function public.sys_push_dispatch(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_n      record;
  v_url    text;
  v_secret text;
  v_subs   jsonb;
begin
  if to_regproc('net.http_post') is null then return; end if;
  select c.value into v_url    from public.sys_config c where c.key = 'push_url';
  select c.value into v_secret from public.sys_config c where c.key = 'push_secret';
  if coalesce(btrim(v_url), '') = '' or coalesce(btrim(v_secret), '') = '' then return; end if;
  select * into v_n from public.sys_notifications n where n.id = p_id;
  if not found then return; end if;
  select coalesce(jsonb_agg(jsonb_build_object('endpoint', s.endpoint, 'p256dh', s.p256dh, 'auth', s.auth)), '[]'::jsonb)
    into v_subs from public.sys_push_subs s where s.email = v_n.email;
  if v_subs = '[]'::jsonb then return; end if;
  execute 'select net.http_post(url := $1, body := $2, headers := $3)'
    using btrim(v_url),
          jsonb_build_object(
            'notification', jsonb_build_object('id', v_n.id, 'company', v_n.company, 'kind', v_n.kind,
                                               'title', v_n.title, 'body', v_n.body, 'ref', v_n.ref, 'url', '/system/'),
            'subscriptions', v_subs),
          jsonb_build_object('Content-Type', 'application/json', 'x-sys-push-secret', btrim(v_secret));
exception when others then
  return;   -- a push problem must never break the business transaction
end;
$$;
revoke execute on function public.sys_push_dispatch(uuid) from public, anon, authenticated;

-- one notification row per distinct recipient (the actor is skipped), then try the push
create or replace function public.sys_notify(p_company text, p_recipients text[], p_actor text, p_kind text,
                                             p_title text, p_body text, p_ref jsonb)
returns void language plpgsql security definer set search_path = '' as $$
declare
  r record;
begin
  for r in
    insert into public.sys_notifications (company, email, kind, title, body, ref)
    select p_company, e.addr, p_kind, p_title, p_body, p_ref
      from (select distinct lower(btrim(u)) as addr from unnest(coalesce(p_recipients, '{}')) as u) e
     where e.addr <> '' and e.addr is distinct from lower(btrim(coalesce(p_actor, '')))
    returning id
  loop
    perform public.sys_push_dispatch(r.id);
  end loop;
end;
$$;
revoke execute on function public.sys_notify(text, text[], text, text, text, text, jsonb) from public, anon, authenticated;

-- ---------- triggers (inventory / permissions / admins) ----------
create or replace function public.sys_trg_move()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_item   record;
  v_wh     text;
  v_rec    text[];
  v_total  numeric;
  v_delta  numeric;
  v_label  text := public.sys_company_label(new.company);
begin
  if new.ref = 'legacy-import' then return new; end if;   -- bulk import: no notification storm
  if new.kind not in ('in','out','adjust') then return new; end if;
  select i.name, i.unit, i.min_qty into v_item from public.sys_items i where i.id = new.item_id;
  select w.name into v_wh from public.sys_warehouses w where w.id = new.warehouse_id;
  v_rec := public.sys_recipients(new.company, 'inventory', 'view');

  if new.kind in ('in','out') then
    perform public.sys_notify(new.company, v_rec, new.by_email, 'stock.' || new.kind,
      case new.kind when 'in' then 'وارد مخزن — ' else 'صادر مخزن — ' end || v_label,
      public.sys_name_of(new.by_email) || (case new.kind when 'in' then ' سجّل وارد ' else ' سجّل صادر ' end)
        || trim_scale(new.qty)::text || ' ' || coalesce(v_item.unit, '')
        || ' من «' || coalesce(v_item.name, '') || '» — ' || coalesce(v_wh, '')
        || ' (الرصيد ' || trim_scale(new.qty_after)::text || ')',
      jsonb_build_object('move', new.id, 'item', new.item_id, 'warehouse', new.warehouse_id, 'qty', new.qty));
  end if;

  if v_item.min_qty is not null then
    select coalesce(sum(s.qty), 0) into v_total from public.sys_stock s where s.item_id = new.item_id;
    v_delta := case new.kind when 'in' then new.qty when 'out' then -new.qty else new.qty end;
    if v_total <= v_item.min_qty and (v_total - v_delta) > v_item.min_qty then
      perform public.sys_notify(new.company, v_rec, null, 'stock.low',
        'نقص مخزون — ' || v_label,
        '«' || coalesce(v_item.name, '') || '» نزل لـ ' || trim_scale(v_total)::text
          || ' ' || coalesce(v_item.unit, '') || ' (الحد الأدنى ' || trim_scale(v_item.min_qty)::text || ')',
        jsonb_build_object('item', new.item_id, 'total', v_total, 'min_qty', v_item.min_qty));
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.sys_trg_move() from public, anon, authenticated;

create or replace function public.sys_trg_count()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_wh text;
begin
  select w.name into v_wh from public.sys_warehouses w where w.id = new.warehouse_id;
  perform public.sys_notify(new.company, public.sys_recipients(new.company, 'inventory', 'approve'), new.created_by,
    'count.pending', 'جرد محتاج موافقة — ' || public.sys_company_label(new.company),
    public.sys_name_of(new.created_by) || ' فتح جرد لمخزن «' || coalesce(v_wh, '') || '» ومحتاج موافقة على الترحيل',
    jsonb_build_object('count', new.id, 'warehouse', new.warehouse_id));
  return new;
end;
$$;
revoke execute on function public.sys_trg_count() from public, anon, authenticated;

create or replace function public.sys_trg_perm()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_email text; v_co text; v_mod text; v_lvl text; v_txt text;
begin
  if tg_op = 'DELETE' then
    v_email := old.email; v_co := old.company; v_mod := old.module; v_lvl := null;
  else
    v_email := new.email; v_co := new.company; v_mod := new.module; v_lvl := new.level;
  end if;
  v_txt := case when v_lvl is null then 'اتشالت صلاحية ' || v_mod else 'صلاحية ' || v_mod || ' بقت ' || v_lvl end;
  perform public.sys_notify(v_co, array[v_email] || public.sys_recipients(v_co, '-', 'view'), public.sys_my_email(),
    'permission', 'تغيير صلاحية — ' || public.sys_company_label(v_co),
    v_email || ': ' || v_txt || ' (بواسطة ' || coalesce(nullif(public.sys_my_email(), ''), '؟') || ')',
    jsonb_build_object('email', v_email, 'module', v_mod, 'level', v_lvl));
  return null;
end;
$$;
revoke execute on function public.sys_trg_perm() from public, anon, authenticated;

create or replace function public.sys_trg_admin()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_email text := case when tg_op = 'DELETE' then old.email else new.email end;
  v_on    boolean := tg_op <> 'DELETE';
begin
  perform public.sys_notify(null, array[v_email] || public.sys_recipients(null, '-', 'view'), public.sys_my_email(),
    'admin', 'تغيير مدير',
    v_email || (case when v_on then ' بقى مدير' else ' اتشال من المديرين' end)
      || ' (بواسطة ' || coalesce(nullif(public.sys_my_email(), ''), '؟') || ')',
    jsonb_build_object('email', v_email, 'is_admin', v_on));
  return null;
end;
$$;
revoke execute on function public.sys_trg_admin() from public, anon, authenticated;

drop trigger if exists sys_notify_move on public.sys_moves;
create trigger sys_notify_move after insert on public.sys_moves
  for each row execute function public.sys_trg_move();

drop trigger if exists sys_notify_count on public.sys_counts;
create trigger sys_notify_count after insert on public.sys_counts
  for each row execute function public.sys_trg_count();

drop trigger if exists sys_notify_perm on public.sys_permissions;
create trigger sys_notify_perm after insert or delete on public.sys_permissions
  for each row execute function public.sys_trg_perm();
drop trigger if exists sys_notify_perm_upd on public.sys_permissions;
create trigger sys_notify_perm_upd after update on public.sys_permissions
  for each row when (old.level is distinct from new.level) execute function public.sys_trg_perm();

drop trigger if exists sys_notify_admin on public.sys_admins;
create trigger sys_notify_admin after insert or delete on public.sys_admins
  for each row execute function public.sys_trg_admin();

-- ---------- client RPCs ----------
create or replace function public.sys_push_subscribe(p_endpoint text, p_p256dh text, p_auth text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me text := public.sys_my_email();
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  if p_endpoint is null or p_endpoint not like 'https://%' or length(p_endpoint) > 2048 then raise exception 'bad endpoint'; end if;
  if coalesce(p_p256dh, '') = '' or length(p_p256dh) > 512 or coalesce(p_auth, '') = '' or length(p_auth) > 512 then
    raise exception 'bad keys';
  end if;
  insert into public.sys_push_subs (email, endpoint, p256dh, auth) values (v_me, p_endpoint, p_p256dh, p_auth)
  on conflict (endpoint) do update set email = excluded.email, p256dh = excluded.p256dh, auth = excluded.auth, created_at = now();
end;
$$;
revoke execute on function public.sys_push_subscribe(text, text, text) from public, anon;
grant execute on function public.sys_push_subscribe(text, text, text) to authenticated;

create or replace function public.sys_push_unsubscribe(p_endpoint text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_me text := public.sys_my_email();
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  delete from public.sys_push_subs where endpoint = p_endpoint and email = v_me;
end;
$$;
revoke execute on function public.sys_push_unsubscribe(text) from public, anon;
grant execute on function public.sys_push_unsubscribe(text) to authenticated;

create or replace function public.sys_notifications_list(p_limit int default 50)
returns table (id uuid, company text, kind text, title text, body text, ref jsonb, created_at timestamptz, read_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_me text := public.sys_my_email();
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  return query
    select n.id, n.company, n.kind, n.title, n.body, n.ref, n.created_at, n.read_at
      from public.sys_notifications n where n.email = v_me
     order by n.created_at desc, n.id
     limit greatest(1, least(coalesce(p_limit, 50), 500));
end;
$$;
revoke execute on function public.sys_notifications_list(int) from public, anon;
grant execute on function public.sys_notifications_list(int) to authenticated;

create or replace function public.sys_notifications_read(p_ids uuid[] default null)
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_me text := public.sys_my_email();
  v_n  int;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  update public.sys_notifications n set read_at = now()
   where n.email = v_me and n.read_at is null and (p_ids is null or n.id = any (p_ids));
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;
revoke execute on function public.sys_notifications_read(uuid[]) from public, anon;
grant execute on function public.sys_notifications_read(uuid[]) to authenticated;

-- «مين عمل إيه وامتى» from sys_audit. Admin sees all; others see inventory rows of companies where they have view+,
-- task rows of companies where they have tasks approve+, and admin/permission lines about themselves.
create or replace function public.sys_activity_list(p_limit int default 100)
returns table (at timestamptz, actor text, company text, module text, action text, summary text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_me    text := public.sys_my_email();
  v_admin boolean;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  return query
    with base as (
      select a.id, a.at, a.actor, a.company, a.action, a.target, a.details,
             case when a.action in ('admin.set','permission.set') then 'users'
                  when a.action like 'task.%' then 'tasks'
                  else 'inventory' end as module
        from public.sys_audit a
    ), vis as (
      select b.* from base b
       where v_admin
          or (b.module = 'inventory' and b.company is not null and public.sys_can(b.company, 'inventory', 'view'))
          or (b.module = 'tasks' and b.company is not null and public.sys_can(b.company, 'tasks', 'approve'))
          or (b.module = 'users' and b.target = v_me)
       order by b.at desc, b.id desc
       limit greatest(1, least(coalesce(p_limit, 100), 1000))
    )
    select v.at, v.actor, v.company, v.module, v.action,
           case
             when v.action = 'admin.set' then v.target || case when (v.details ->> 'on')::boolean then ' بقى مدير' else ' اتشال من المديرين' end
             when v.action = 'permission.set' then v.target || ': ' || coalesce(v.details ->> 'module', '')
                  || case when v.details ->> 'level' is null then ' — اتشالت الصلاحية' else ' — ' || (v.details ->> 'level') end
             when v.action = 'stock.in'  then 'وارد ' || (v.details ->> 'qty') || ' من «' || coalesce(it.name, '؟') || '»'
             when v.action = 'stock.out' then 'صادر ' || (v.details ->> 'qty') || ' من «' || coalesce(it.name, '؟') || '»'
             when v.action = 'stock.transfer' then 'تحويل ' || (v.details ->> 'qty') || ' من «' || coalesce(it.name, '؟') || '»'
             when v.action = 'item.save' then case when (v.details ->> 'created')::boolean then 'صنف جديد «' else 'تعديل صنف «' end || coalesce(v.details ->> 'name', '') || '»'
             when v.action = 'warehouse.save' then case when (v.details ->> 'created')::boolean then 'مخزن جديد «' else 'تعديل مخزن «' end || coalesce(v.details ->> 'name', '') || '»'
             when v.action = 'count.start' then 'فتح جرد'
             when v.action = 'count.post' then 'رحّل جرد (' || coalesce(v.details ->> 'adjusted', '0') || ' تسوية من ' || coalesce(v.details ->> 'lines', '0') || ' سطر)'
             when v.action = 'legacy.import' then 'استيراد المخزون القديم (' || coalesce(v.details ->> 'imported', '0') || ' صنف)'
             when v.action like 'task.%' then coalesce(v.details ->> 'summary', v.action) || ' — «' || coalesce(v.details ->> 'title', '') || '»'
             else v.action
           end
      from vis v
      left join public.sys_items it on it.id::text = v.target and v.action like 'stock.%'
     order by v.at desc, v.id desc;
end;
$$;
revoke execute on function public.sys_activity_list(int) from public, anon;
grant execute on function public.sys_activity_list(int) to authenticated;



-- ---------------------------------------------------------------------------------------
-- بعد الـ Run (يدوي، عبدالله بس) — مش جزء من الـ transaction اللي فوق:
-- 1) فعّل pg_net: Dashboard ← Database ← Extensions ← pg_net
--    https://supabase.com/dashboard/project/snrsfpprlynixotjipmo/database/extensions
-- 2) دخّل القيمتين (نفس السر اللي في Netlify باسم SYS_PUSH_SECRET). ما تحطّش السر في أي ملف في الريبو:
--      insert into public.sys_config (key, value) values
--        ('push_url',    'https://jaguarsmart.com/api/sys-push'),
--        ('push_secret', '<نفس قيمة SYS_PUSH_SECRET>')
--      on conflict (key) do update set value = excluded.value;
-- من غير الخطوتين دول: الإشعارات بتتحفظ وتبان جوه النظام بس (مفيش Push للموبايل) ومفيش أي خطأ.

-- #####################################################################################
-- ## from AIX migration 116_sys_tasks.sql
-- #####################################################################################
-- ---------- tables ----------
create table if not exists public.sys_tasks (
  id                  uuid primary key default gen_random_uuid(),
  company             text not null references public.sys_companies(id),
  title               text not null check (btrim(title) <> '' and length(title) <= 200),
  details             text check (details is null or length(details) <= 4000),
  assignee            text not null check (assignee = lower(assignee)),
  assigned_by         text not null check (assigned_by = lower(assigned_by)),
  due_at              timestamptz,
  priority            text not null default 'normal' check (priority in ('low','normal','high','urgent')),
  important           boolean not null default false,
  status              text not null default 'new' check (status in ('new','doing','blocked','review','done','cancelled')),
  blocked_reason      text,
  proof_photo         text check (proof_photo is null or (proof_photo like 'data:image/%' and length(proof_photo) <= 1500000)),
  done_by             text,
  done_at             timestamptz,
  approved_by         text,
  approved_at         timestamptz,
  overdue_notified_at timestamptz,
  created_at          timestamptz not null default now(),
  updated_at          timestamptz not null default now(),
  check (status <> 'blocked' or coalesce(btrim(blocked_reason), '') <> '')
);
create index if not exists sys_tasks_assignee_idx on public.sys_tasks (assignee, status, due_at);
create index if not exists sys_tasks_assigned_by_idx on public.sys_tasks (assigned_by, status);
create index if not exists sys_tasks_company_idx on public.sys_tasks (company, status, due_at);

create table if not exists public.sys_task_comments (
  id       uuid primary key default gen_random_uuid(),
  task_id  uuid not null references public.sys_tasks(id) on delete cascade,
  at       timestamptz not null default now(),
  by_email text,
  kind     text not null default 'comment' check (kind in ('comment','status','approval')),
  body     text not null check (btrim(body) <> '' and length(body) <= 2000)
);
create index if not exists sys_task_comments_task_idx on public.sys_task_comments (task_id, at);

alter table public.sys_tasks         enable row level security;
alter table public.sys_task_comments enable row level security;
revoke all on public.sys_tasks, public.sys_task_comments from anon, authenticated;

-- ---------- internal helpers ----------
create or replace function public.sys_status_label(p_status text)
returns text language sql immutable set search_path = '' as $$
  select case p_status when 'new' then 'جديدة' when 'doing' then 'شغال' when 'blocked' then 'واقفة'
                       when 'review' then 'مستنية موافقة' when 'done' then 'خلصت' when 'cancelled' then 'اتراجعت'
                       else coalesce(p_status, '') end;
$$;
revoke execute on function public.sys_status_label(text) from public, anon, authenticated;

-- my role on a task: 'manager' (assigner / admin / tasks-approve on the company), 'assignee', or null
create or replace function public.sys_task_role(p_id uuid)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_me text := public.sys_my_email();
  t    record;
begin
  select s.company, s.assignee, s.assigned_by into t from public.sys_tasks s where s.id = p_id;
  if not found or v_me = '' then return null; end if;
  if t.assigned_by = v_me or public.sys_is_admin() or public.sys_can(t.company, 'tasks', 'approve') then return 'manager'; end if;
  if t.assignee = v_me then return 'assignee'; end if;
  return null;
end;
$$;
revoke execute on function public.sys_task_role(uuid) from public, anon, authenticated;

-- overdue: notify assignee + assigner once per task. Called from the list functions (and optionally pg_cron).
create or replace function public.sys_tasks_scan_overdue()
returns int language plpgsql security definer set search_path = '' as $$
declare
  r   record;
  v_n int := 0;
begin
  for r in
    update public.sys_tasks t set overdue_notified_at = now()
     where t.status in ('new','doing','blocked') and t.due_at is not null and t.due_at < now()
       and t.overdue_notified_at is null
    returning t.id, t.company, t.title, t.assignee, t.assigned_by, t.due_at
  loop
    perform public.sys_notify(r.company, array[r.assignee, r.assigned_by], null, 'task.overdue',
      'مهمة متأخرة — ' || public.sys_company_label(r.company),
      '«' || r.title || '» على ' || public.sys_name_of(r.assignee) || ' — ميعادها كان '
        || to_char(r.due_at at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI'),
      jsonb_build_object('task', r.id));
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$$;
revoke execute on function public.sys_tasks_scan_overdue() from public, anon, authenticated;

-- shared row shape for «شغلي النهارده» and the manager board
create or replace function public.sys_task_rows(p_company text, p_board boolean)
returns table (id uuid, company text, company_name text, title text, details text, assignee text, assignee_name text,
               assigned_by text, assigned_by_name text, due_at timestamptz, priority text, important boolean,
               status text, blocked_reason text, has_proof boolean, overdue boolean, comments int,
               mine boolean, can_manage boolean, created_at timestamptz, updated_at timestamptz)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_me    text := public.sys_my_email();
  v_admin boolean := public.sys_is_admin();
begin
  return query
    select t.id, t.company, c.name, t.title, t.details, t.assignee, public.sys_name_of(t.assignee),
           t.assigned_by, public.sys_name_of(t.assigned_by), t.due_at, t.priority, t.important,
           t.status, t.blocked_reason, t.proof_photo is not null,
           (t.status in ('new','doing','blocked') and t.due_at is not null and t.due_at < now()),
           (select count(*)::int from public.sys_task_comments k where k.task_id = t.id and k.kind = 'comment'),
           t.assignee = v_me,
           (t.assigned_by = v_me or v_admin or public.sys_can(t.company, 'tasks', 'approve')),
           t.created_at, t.updated_at
      from public.sys_tasks t join public.sys_companies c on c.id = t.company and c.active
     where (p_company is null or t.company = p_company)
       and (
         (p_board and (v_admin or public.sys_can(t.company, 'tasks', 'approve')))
         or (not p_board and (t.assignee = v_me or t.assigned_by = v_me) and public.sys_can(t.company, 'tasks', 'view'))
       )
       and (t.status not in ('done','cancelled')
            or coalesce(t.done_at, t.updated_at) > now() - case when p_board then interval '7 days' else interval '1 day' end)
     order by (t.status in ('done','cancelled')), t.due_at nulls last, t.created_at;
end;
$$;
revoke execute on function public.sys_task_rows(text, boolean) from public, anon, authenticated;

-- ---------- client RPCs ----------
-- people a task can go to in a company: admins + anyone with any permission there
create or replace function public.sys_task_people(p_company text)
returns table (email text, name text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not public.sys_can(p_company, 'tasks', 'view') then raise exception 'not allowed'; end if;
  return query
    select x.e, public.sys_name_of(x.e) from (
      select a.email as e from public.sys_admins a
      union select p.email from public.sys_permissions p where p.company = p_company
    ) x order by 2;
end;
$$;
revoke execute on function public.sys_task_people(text) from public, anon;
grant execute on function public.sys_task_people(text) to authenticated;

-- «شغلي النهارده»: tasks on me or given by me (open + closed in the last day). p_company null = all my companies.
create or replace function public.sys_my_tasks(p_company text default null)
returns table (id uuid, company text, company_name text, title text, details text, assignee text, assignee_name text,
               assigned_by text, assigned_by_name text, due_at timestamptz, priority text, important boolean,
               status text, blocked_reason text, has_proof boolean, overdue boolean, comments int,
               mine boolean, can_manage boolean, created_at timestamptz, updated_at timestamptz)
language plpgsql volatile security definer set search_path = '' as $$
begin
  if public.sys_my_email() = '' then raise exception 'not signed in'; end if;
  perform public.sys_tasks_scan_overdue();
  return query select * from public.sys_task_rows(p_company, false);
end;
$$;
revoke execute on function public.sys_my_tasks(text) from public, anon;
grant execute on function public.sys_my_tasks(text) to authenticated;

-- manager board: every task of the companies where I am admin / tasks-approve (open + closed in the last 7 days)
create or replace function public.sys_tasks_board(p_company text default null)
returns table (id uuid, company text, company_name text, title text, details text, assignee text, assignee_name text,
               assigned_by text, assigned_by_name text, due_at timestamptz, priority text, important boolean,
               status text, blocked_reason text, has_proof boolean, overdue boolean, comments int,
               mine boolean, can_manage boolean, created_at timestamptz, updated_at timestamptz)
language plpgsql volatile security definer set search_path = '' as $$
begin
  if p_company is null then
    if not public.sys_is_admin() and not exists (
      select 1 from public.sys_permissions p where p.email = public.sys_my_email() and p.module = 'tasks' and p.level = 'approve')
    then raise exception 'not allowed'; end if;
  elsif not public.sys_can(p_company, 'tasks', 'approve') then
    raise exception 'not allowed';
  end if;
  perform public.sys_tasks_scan_overdue();
  return query select * from public.sys_task_rows(p_company, true);
end;
$$;
revoke execute on function public.sys_tasks_board(text) from public, anon;
grant execute on function public.sys_tasks_board(text) to authenticated;

create or replace function public.sys_task_get(p_id uuid)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_role text := public.sys_task_role(p_id);
  v_out  json;
begin
  if v_role is null then raise exception 'not allowed'; end if;
  select json_build_object(
           'id', t.id, 'company', t.company, 'company_name', public.sys_company_label(t.company),
           'title', t.title, 'details', t.details,
           'assignee', t.assignee, 'assignee_name', public.sys_name_of(t.assignee),
           'assigned_by', t.assigned_by, 'assigned_by_name', public.sys_name_of(t.assigned_by),
           'due_at', t.due_at, 'priority', t.priority, 'important', t.important, 'status', t.status,
           'blocked_reason', t.blocked_reason, 'proof_photo', t.proof_photo,
           'done_by', t.done_by, 'done_at', t.done_at, 'approved_by', t.approved_by, 'approved_at', t.approved_at,
           'created_at', t.created_at, 'updated_at', t.updated_at, 'my_role', v_role,
           'overdue', (t.status in ('new','doing','blocked') and t.due_at is not null and t.due_at < now()),
           'comments', coalesce((select json_agg(json_build_object('id', k.id, 'at', k.at, 'by', k.by_email,
                                   'by_name', public.sys_name_of(k.by_email), 'kind', k.kind, 'body', k.body) order by k.at)
                                   from public.sys_task_comments k where k.task_id = t.id), '[]'::json))
    into v_out from public.sys_tasks t where t.id = p_id;
  return v_out;
end;
$$;
revoke execute on function public.sys_task_get(uuid) from public, anon;
grant execute on function public.sys_task_get(uuid) to authenticated;

-- create (p_id null) or edit. Create: tasks>=view for myself, tasks>=edit for someone else. Edit: manager only.
create or replace function public.sys_task_save(p_id uuid, p_company text, p_title text, p_details text, p_assignee text,
                                                p_due_at timestamptz, p_priority text default 'normal', p_important boolean default false)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_me       text := public.sys_my_email();
  v_assignee text := lower(btrim(coalesce(p_assignee, '')));
  v_title    text := btrim(coalesce(p_title, ''));
  v_id       uuid;
  v_old      record;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  if v_title = '' then raise exception 'title required'; end if;
  if v_assignee = '' then v_assignee := v_me; end if;
  if coalesce(p_priority, 'normal') not in ('low','normal','high','urgent') then raise exception 'bad priority'; end if;
  if not public.sys_can(p_company, 'tasks', 'view') then raise exception 'not allowed'; end if;
  if v_assignee <> v_me and not public.sys_can(p_company, 'tasks', 'edit') then
    raise exception 'not allowed to assign to others';
  end if;
  if not exists (select 1 from public.sys_admins a where a.email = v_assignee)
     and not exists (select 1 from public.sys_permissions p where p.company = p_company and p.email = v_assignee) then
    raise exception 'assignee is not in this company';
  end if;

  if p_id is null then
    insert into public.sys_tasks (company, title, details, assignee, assigned_by, due_at, priority, important)
    values (p_company, v_title, nullif(btrim(coalesce(p_details, '')), ''), v_assignee, v_me, p_due_at,
            coalesce(p_priority, 'normal'), coalesce(p_important, false))
    returning id into v_id;
    perform public.sys_log('task.create', p_company, v_id::text,
      jsonb_build_object('title', v_title, 'assignee', v_assignee, 'summary', 'مهمة جديدة لـ ' || public.sys_name_of(v_assignee)));
  else
    select * into v_old from public.sys_tasks t where t.id = p_id for update;
    if not found then raise exception 'task not found'; end if;
    if public.sys_task_role(p_id) is distinct from 'manager' then raise exception 'not allowed'; end if;
    if v_old.company <> p_company then raise exception 'company cannot change'; end if;
    if v_old.status in ('done','cancelled') then raise exception 'task is closed'; end if;
    update public.sys_tasks
       set title = v_title, details = nullif(btrim(coalesce(p_details, '')), ''), assignee = v_assignee,
           due_at = p_due_at, priority = coalesce(p_priority, 'normal'), important = coalesce(p_important, false),
           overdue_notified_at = case when p_due_at is distinct from v_old.due_at then null else overdue_notified_at end,
           updated_at = now()
     where id = p_id returning id into v_id;
    perform public.sys_log('task.edit', p_company, v_id::text,
      jsonb_build_object('title', v_title, 'assignee', v_assignee, 'summary', 'تعديل مهمة'));
  end if;
  return v_id;
end;
$$;
revoke execute on function public.sys_task_save(uuid, text, text, text, text, timestamptz, text, boolean) from public, anon;
grant execute on function public.sys_task_save(uuid, text, text, text, text, timestamptz, text, boolean) to authenticated;

-- one tap: doing / blocked (+reason) / done / cancelled (manager) / new (reopen, manager). Returns the resulting status.
create or replace function public.sys_task_set_status(p_id uuid, p_status text, p_reason text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_me     text := public.sys_my_email();
  v_role   text := public.sys_task_role(p_id);
  t        record;
  v_new    text := p_status;
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
begin
  if v_role is null then raise exception 'not allowed'; end if;
  if p_status is null or p_status not in ('new','doing','blocked','done','cancelled') then raise exception 'bad status'; end if;
  select * into t from public.sys_tasks s where s.id = p_id for update;
  if p_status = 'blocked' and v_reason is null then raise exception 'reason required'; end if;
  if p_status in ('cancelled','new') and v_role <> 'manager' then raise exception 'only the assigner can do this'; end if;
  if t.status in ('done','cancelled') and v_role <> 'manager' then raise exception 'task is closed'; end if;
  if t.status = 'review' and p_status = 'done' then raise exception 'waiting for approval: use approve'; end if;
  -- important task closed by someone other than its assigner -> review (needs approval)
  if p_status = 'done' and t.important and t.assigned_by <> v_me then v_new := 'review'; end if;

  update public.sys_tasks
     set status = v_new,
         blocked_reason = case when v_new = 'blocked' then v_reason else null end,
         done_by = case when v_new in ('done','review') then v_me when v_new in ('new','doing','blocked') then null else done_by end,
         done_at = case when v_new in ('done','review') then now() when v_new in ('new','doing','blocked') then null else done_at end,
         approved_by = case when v_new = 'done' and t.important then v_me else null end,
         approved_at = case when v_new = 'done' and t.important then now() else null end,
         updated_at = now()
   where id = p_id;
  insert into public.sys_task_comments (task_id, by_email, kind, body)
  values (p_id, v_me, 'status', public.sys_status_label(t.status) || ' ← ' || public.sys_status_label(v_new)
                                 || coalesce(' — ' || v_reason, ''));
  perform public.sys_log('task.status', t.company, p_id::text,
    jsonb_build_object('title', t.title, 'from', t.status, 'to', v_new, 'reason', v_reason,
                       'summary', 'الحالة بقت ' || public.sys_status_label(v_new)));
  return v_new;
end;
$$;
revoke execute on function public.sys_task_set_status(uuid, text, text) from public, anon;
grant execute on function public.sys_task_set_status(uuid, text, text) to authenticated;

-- approve / reject an important task waiting in review. Reject needs a note and sends it back to «شغال».
create or replace function public.sys_task_approve(p_id uuid, p_ok boolean, p_note text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_me   text := public.sys_my_email();
  t      record;
  v_note text := nullif(btrim(coalesce(p_note, '')), '');
begin
  if public.sys_task_role(p_id) is distinct from 'manager' then raise exception 'not allowed'; end if;
  if p_ok is null then raise exception 'bad flag'; end if;
  select * into t from public.sys_tasks s where s.id = p_id for update;
  if t.status <> 'review' then raise exception 'task is not waiting for approval'; end if;
  if not p_ok and v_note is null then raise exception 'reason required'; end if;
  if p_ok then
    update public.sys_tasks set status = 'done', approved_by = v_me, approved_at = now(), updated_at = now() where id = p_id;
  else
    update public.sys_tasks set status = 'doing', done_by = null, done_at = null, updated_at = now() where id = p_id;
  end if;
  insert into public.sys_task_comments (task_id, by_email, kind, body)
  values (p_id, v_me, 'approval', case when p_ok then 'اتوافق عليها' else 'اترفضت' end || coalesce(' — ' || v_note, ''));
  perform public.sys_log('task.approve', t.company, p_id::text,
    jsonb_build_object('title', t.title, 'ok', p_ok, 'note', v_note,
                       'summary', case when p_ok then 'موافقة على مهمة' else 'رفض مهمة' end));
  return case when p_ok then 'done' else 'doing' end;
end;
$$;
revoke execute on function public.sys_task_approve(uuid, boolean, text) from public, anon;
grant execute on function public.sys_task_approve(uuid, boolean, text) to authenticated;

create or replace function public.sys_task_comment(p_id uuid, p_body text)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id   uuid;
  v_body text := btrim(coalesce(p_body, ''));
begin
  if public.sys_task_role(p_id) is null then raise exception 'not allowed'; end if;
  if v_body = '' then raise exception 'empty comment'; end if;
  insert into public.sys_task_comments (task_id, by_email, kind, body)
  values (p_id, public.sys_my_email(), 'comment', left(v_body, 2000)) returning id into v_id;
  return v_id;
end;
$$;
revoke execute on function public.sys_task_comment(uuid, text) from public, anon;
grant execute on function public.sys_task_comment(uuid, text) to authenticated;

-- proof photo: a compressed data:image/... string from the phone (max ~1.5 MB of text). null removes it.
create or replace function public.sys_task_set_proof(p_id uuid, p_photo text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  t record;
begin
  if public.sys_task_role(p_id) is null then raise exception 'not allowed'; end if;
  if p_photo is not null and (p_photo not like 'data:image/%' or length(p_photo) > 1500000) then raise exception 'bad photo'; end if;
  select s.company, s.title into t from public.sys_tasks s where s.id = p_id;
  update public.sys_tasks set proof_photo = p_photo, updated_at = now() where id = p_id;
  insert into public.sys_task_comments (task_id, by_email, kind, body)
  values (p_id, public.sys_my_email(), 'status', case when p_photo is null then 'شال صورة الإثبات' else 'رفع صورة إثبات' end);
  perform public.sys_log('task.proof', t.company, p_id::text,
    jsonb_build_object('title', t.title, 'summary', case when p_photo is null then 'شال صورة الإثبات' else 'صورة إثبات' end));
end;
$$;
revoke execute on function public.sys_task_set_proof(uuid, text) from public, anon;
grant execute on function public.sys_task_set_proof(uuid, text) to authenticated;

-- ---------- notification triggers ----------
create or replace function public.sys_trg_task()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_label text := public.sys_company_label(new.company);
  v_due   text := case when new.due_at is null then 'من غير ميعاد'
                       else 'الميعاد ' || to_char(new.due_at at time zone 'Africa/Cairo', 'YYYY-MM-DD HH24:MI') end;
  v_ref   jsonb := jsonb_build_object('task', new.id);
begin
  if tg_op = 'INSERT' then
    perform public.sys_notify(new.company, array[new.assignee], new.assigned_by, 'task.assigned',
      'مهمة جديدة — ' || v_label,
      public.sys_name_of(new.assigned_by) || ' ادّاك: «' || new.title || '» — ' || v_due, v_ref);
    return null;
  end if;

  if new.assignee is distinct from old.assignee then
    perform public.sys_notify(new.company, array[new.assignee], v_me, 'task.assigned',
      'مهمة جديدة — ' || v_label,
      public.sys_name_of(coalesce(nullif(v_me, ''), new.assigned_by)) || ' ادّاك: «' || new.title || '» — ' || v_due, v_ref);
  end if;

  if new.status is distinct from old.status then
    if new.status = 'done' and old.status = 'review' then
      perform public.sys_notify(new.company, array[new.assignee], v_me, 'task.approved',
        'اتوافق على مهمتك — ' || v_label, '«' || new.title || '» اتقفلت بموافقة ' || public.sys_name_of(v_me), v_ref);
    elsif new.status = 'doing' and old.status = 'review' then
      perform public.sys_notify(new.company, array[new.assignee], v_me, 'task.rejected',
        'مهمة رجعتلك — ' || v_label, '«' || new.title || '» اترفضت ورجعت «شغال» — شوف التعليق', v_ref);
    elsif new.status = 'done' then
      perform public.sys_notify(new.company, array[new.assigned_by, new.assignee], v_me, 'task.done',
        'مهمة خلصت — ' || v_label, public.sys_name_of(v_me) || ' خلّص «' || new.title || '»', v_ref);
    elsif new.status = 'review' then
      perform public.sys_notify(new.company, array[new.assigned_by], v_me, 'task.review',
        'مهمة مستنية موافقتك — ' || v_label, public.sys_name_of(v_me) || ' خلّص «' || new.title || '» ومستني موافقتك', v_ref);
    elsif new.status = 'blocked' then
      perform public.sys_notify(new.company, array[new.assigned_by], v_me, 'task.blocked',
        'مهمة واقفة — ' || v_label,
        '«' || new.title || '» واقفة عند ' || public.sys_name_of(new.assignee) || ': ' || coalesce(new.blocked_reason, ''), v_ref);
    elsif new.status = 'cancelled' then
      perform public.sys_notify(new.company, array[new.assignee], v_me, 'task.cancelled',
        'مهمة اتراجعت — ' || v_label, '«' || new.title || '» اتلغت بواسطة ' || public.sys_name_of(v_me), v_ref);
    end if;
  end if;
  return null;
end;
$$;
revoke execute on function public.sys_trg_task() from public, anon, authenticated;

create or replace function public.sys_trg_task_comment()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  t record;
begin
  if new.kind <> 'comment' then return null; end if;
  select s.company, s.title, s.assignee, s.assigned_by into t from public.sys_tasks s where s.id = new.task_id;
  perform public.sys_notify(t.company, array[t.assignee, t.assigned_by], new.by_email, 'task.comment',
    'تعليق على مهمة — ' || public.sys_company_label(t.company),
    public.sys_name_of(new.by_email) || ' على «' || t.title || '»: ' || left(new.body, 140),
    jsonb_build_object('task', new.task_id));
  return null;
end;
$$;
revoke execute on function public.sys_trg_task_comment() from public, anon, authenticated;

drop trigger if exists sys_notify_task_ins on public.sys_tasks;
create trigger sys_notify_task_ins after insert on public.sys_tasks
  for each row execute function public.sys_trg_task();
drop trigger if exists sys_notify_task_upd on public.sys_tasks;
create trigger sys_notify_task_upd after update on public.sys_tasks
  for each row when (old.status is distinct from new.status or old.assignee is distinct from new.assignee)
  execute function public.sys_trg_task();
drop trigger if exists sys_notify_task_comment on public.sys_task_comments;
create trigger sys_notify_task_comment after insert on public.sys_task_comments
  for each row execute function public.sys_trg_task_comment();



-- ---------------------------------------------------------------------------------------
-- اختياري (عبدالله بس، بعد الـ Run): فحص التأخير كل ربع ساعة حتى لو محدش فاتح التطبيق.
-- محتاج extension pg_cron (Dashboard ← Database ← Extensions ← pg_cron)، وبعدين:
--   select cron.schedule('sys-tasks-overdue', '*/15 * * * *', $$select public.sys_tasks_scan_overdue()$$);
-- من غيره: التأخير بيتفحص كل ما حد يفتح «شغلي النهارده» أو لوحة المدير.

-- #####################################################################################
-- ## from AIX migration 117_sys_crm.sql
-- #####################################################################################
-- ---------- internal helpers ----------
-- text from the old CRM (an email, or a team member's name like «هاجر») -> lower email, or null when it can't be tied to one person
create or replace function public.sys_crm_owner_email(p_who text)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v text := btrim(coalesce(p_who, ''));
  v_e text;
  v_n int;
begin
  if v = '' then return null; end if;
  if position('@' in v) > 0 then return lower(v); end if;
  select min(lower(btrim(t.email::text))), count(distinct lower(btrim(t.email::text))) into v_e, v_n
    from public.sys_l_team_members t where btrim(t.name::text) = v and coalesce(btrim(t.email::text), '') <> '';
  if v_n = 1 then return v_e; end if;
  return null;
end;
$$;
revoke execute on function public.sys_crm_owner_email(text) from public, anon, authenticated;

-- my level in sales for tuya-suez: 0 none, 1 view, 2 edit, 3 approve; admins = 9
create or replace function public.sys_crm_level()
returns int language plpgsql stable security definer set search_path = '' as $$
declare v_me text := public.sys_my_email();
begin
  if v_me = '' then return 0; end if;
  if public.sys_is_admin() then return 9; end if;
  if not exists (select 1 from public.sys_companies c where c.id = 'tuya-suez' and c.active) then return 0; end if;
  return coalesce((select public.sys_rank(p.level) from public.sys_permissions p
                    where p.company = 'tuya-suez' and p.email = v_me and p.module = 'sales'), 0);
end;
$$;
revoke execute on function public.sys_crm_level() from public, anon, authenticated;

-- is this lead mine (created by me, or assigned to my email / my name)? admins: always
create or replace function public.sys_crm_lead_visible(p_created_by text, p_assigned_to text)
returns boolean language sql stable security definer set search_path = '' as $$
  select public.sys_is_admin()
      or (public.sys_my_email() <> '' and (
            lower(btrim(coalesce(p_created_by, ''))) = public.sys_my_email()
         or public.sys_crm_owner_email(p_assigned_to) = public.sys_my_email()));
$$;
revoke execute on function public.sys_crm_lead_visible(text, text) from public, anon, authenticated;

create or replace function public.sys_crm_digits(p text)
returns text language sql immutable set search_path = '' as $$
  select right(regexp_replace(coalesce(p, ''), '\D', '', 'g'), 10);
$$;
revoke execute on function public.sys_crm_digits(text) from public, anon, authenticated;

-- ---------- me / people ----------
create or replace function public.sys_crm_me()
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv int := public.sys_crm_level();
  v_fp boolean := false;
  v_fd boolean := false;
begin
  if v_lv = 0 then raise exception 'not allowed'; end if;
  begin
    select coalesce(s.free_price, false), coalesce(s.free_discount, false) into v_fp, v_fd from public.sys_l_app_settings s where s.id = 1;
  exception when others then v_fp := false; v_fd := false;
  end;
  return json_build_object('level', v_lv, 'is_admin', v_lv = 9, 'free_price', coalesce(v_fp, false) or v_lv = 9,
                           'free_discount', coalesce(v_fd, false) or v_lv = 9);
end;
$$;
revoke execute on function public.sys_crm_me() from public, anon;
grant execute on function public.sys_crm_me() to authenticated;

-- who a lead can be given to (admin screen «توزيع»): admins + anyone with sales on tuya-suez
create or replace function public.sys_crm_people()
returns table (email text, name text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if public.sys_crm_level() = 0 then raise exception 'not allowed'; end if;
  return query
    select x.e, public.sys_name_of(x.e) from (
      select a.email as e from public.sys_admins a
      union select p.email from public.sys_permissions p where p.company = 'tuya-suez' and p.module = 'sales'
    ) x order by 2;
end;
$$;
revoke execute on function public.sys_crm_people() from public, anon;
grant execute on function public.sys_crm_people() to authenticated;

-- ---------- leads ----------
-- p_scope: 'mine' (default) | 'all' (admin) | 'unassigned' (admin). Returns {counts:{status:n}, total, rows:[...]} (max 500 rows)
create or replace function public.sys_crm_leads(p_q text default null, p_status text default null, p_scope text default 'mine')
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv    int := public.sys_crm_level();
  v_me    text := public.sys_my_email();
  v_q     text := nullif(btrim(coalesce(p_q, '')), '');
  v_scope text := coalesce(nullif(p_scope, ''), 'mine');
  v_out   json;
begin
  if v_lv = 0 then raise exception 'not allowed'; end if;
  if v_lv < 9 then v_scope := 'mine'; end if;
  with base as (
    select l.*, public.sys_crm_owner_email(l.assigned_to::text) as own_assigned,
           nullif(lower(btrim(coalesce(l.created_by::text, ''))), '') as own_created
      from public.sys_l_leads l
  ), scoped as (
    select b.* from base b
     where case v_scope
             when 'all' then true
             when 'unassigned' then b.own_assigned is null and b.own_created is null
             else (b.own_created = v_me or b.own_assigned = v_me)
           end
  ), filtered as (
    select s.* from scoped s
     where (v_q is null or s.name::text ilike '%' || v_q || '%' or coalesce(s.area::text, '') ilike '%' || v_q || '%'
            or (public.sys_crm_digits(v_q) <> '' and public.sys_crm_digits(s.phone::text) like '%' || public.sys_crm_digits(v_q) || '%'))
  )
  select json_build_object(
    'scope', v_scope,
    'total', (select count(*) from filtered),
    'counts', coalesce((select json_object_agg(c.st, c.n) from (select f.status::text as st, count(*) as n from filtered f group by 1) c), '{}'::json),
    'rows', coalesce((select json_agg(r.j order by r.created_at desc) from (
        select f.created_at,
               (to_jsonb(f) - 'own_assigned' - 'own_created') || jsonb_build_object(
                 'id', f.id::text,
                 'owner_email', coalesce(f.own_assigned, f.own_created),
                 'owner_name', case when coalesce(f.own_assigned, f.own_created) is null then null
                                    else public.sys_name_of(coalesce(f.own_assigned, f.own_created)) end,
                 'unassigned', f.own_assigned is null and f.own_created is null,
                 'quote_count', (select count(*) from public.sys_l_quotations q where q.lead_id::text = f.id::text),
                 'accepted_total', (select sum(q.total) from public.sys_l_quotations q where q.lead_id::text = f.id::text and q.status = 'accepted'),
                 'last_follow_up_at', (select max(u.created_at) from public.sys_l_follow_ups u where u.lead_id::text = f.id::text)
               ) as j
          from filtered f
         where p_status is null or p_status = '' or f.status::text = p_status
         order by f.created_at desc
         limit 500) r), '[]'::json)
  ) into v_out;
  return v_out;
end;
$$;
revoke execute on function public.sys_crm_leads(text, text, text) from public, anon;
grant execute on function public.sys_crm_leads(text, text, text) to authenticated;

-- one lead with everything around it
create or replace function public.sys_crm_lead_get(p_id text)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv   int := public.sys_crm_level();
  v_lead jsonb;
  v_ok   boolean;
  v_ph   text;
  v_inst json := '[]'::json;
  v_int  json := '[]'::json;
  v_tsk  json := '[]'::json;
begin
  if v_lv = 0 then raise exception 'not allowed'; end if;
  select to_jsonb(l), public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text), public.sys_crm_digits(l.phone::text)
    into v_lead, v_ok, v_ph from public.sys_l_leads l where l.id::text = p_id;
  if v_lead is null then raise exception 'lead not found'; end if;
  if not v_ok then raise exception 'not allowed'; end if;
  v_lead := v_lead || jsonb_build_object('id', p_id,
    'owner_email', coalesce(public.sys_crm_owner_email(v_lead ->> 'assigned_to'), nullif(lower(btrim(coalesce(v_lead ->> 'created_by', ''))), '')));
  v_lead := v_lead || jsonb_build_object('owner_name', case when v_lead ->> 'owner_email' is null then null else public.sys_name_of(v_lead ->> 'owner_email') end);
  -- the old CRM's task screen logs calls in «interactions»; installs are matched by phone (installations has no lead link)
  begin
    select coalesce(json_agg(to_jsonb(i) order by i.created_at desc), '[]'::json) into v_int
      from public.sys_l_interactions i where i.lead_id::text = p_id;
  exception when undefined_table or undefined_column then v_int := '[]'::json;
  end;
  begin
    select coalesce(json_agg(to_jsonb(t) || jsonb_build_object('id', t.id::text) order by t.due_at nulls last), '[]'::json) into v_tsk
      from public.sys_l_tasks t where t.lead_id::text = p_id and t.status = 'open';
  exception when undefined_table or undefined_column then v_tsk := '[]'::json;
  end;
  if v_ph <> '' then
    begin
      select coalesce(json_agg(json_build_object('id', s.id::text, 'customer_name', s.customer_name, 'area', s.area,
               'technician', s.technician, 'scheduled_date', s.scheduled_date, 'scheduled_time', s.scheduled_time,
               'status', s.status, 'notes', s.notes) order by s.scheduled_date desc nulls last), '[]'::json) into v_inst
        from public.sys_l_installations s where public.sys_crm_digits(s.phone::text) = v_ph;
    exception when undefined_table or undefined_column then v_inst := '[]'::json;
    end;
  end if;
  return json_build_object(
    'lead', v_lead,
    'can_edit', v_lv >= 2,
    'follow_ups', coalesce((select json_agg(json_build_object('note', u.note, 'done_by', u.done_by,
                    'done_by_name', public.sys_name_of(u.done_by::text), 'created_at', u.created_at) order by u.created_at desc)
                    from public.sys_l_follow_ups u where u.lead_id::text = p_id), '[]'::json),
    'interactions', v_int,
    'tasks', v_tsk,
    'installations', v_inst,
    'quotations', coalesce((select json_agg(json_build_object('id', q.id::text, 'quote_number', q.quote_number, 'quote_date', q.quote_date,
                    'total', q.total, 'status', q.status, 'discount_status', q.discount_status, 'created_by', q.created_by)
                    order by q.created_at desc) from public.sys_l_quotations q where q.lead_id::text = p_id), '[]'::json)
  );
end;
$$;
revoke execute on function public.sys_crm_lead_get(text) from public, anon;
grant execute on function public.sys_crm_lead_get(text) to authenticated;

-- add (p_id null) or edit a lead. p_data keys: name, phone, area, source, client_type, status, budget, next_follow_up, notes,
-- assigned_to (admin only). Returns the lead id. Refuses a phone that is already a lead.
create or replace function public.sys_crm_lead_save(p_id text, p_data jsonb)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_lv   int := public.sys_crm_level();
  v_me   text := public.sys_my_email();
  v_d    jsonb := coalesce(p_data, '{}'::jsonb);
  r      public.sys_l_leads%rowtype;
  v_old  jsonb;
  v_id   public.sys_l_leads.id%type;
  v_dup  text;
  v_ok   boolean;
  v_to   text;
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  -- clean the text fields; empty -> null
  select jsonb_object_agg(k, case when jsonb_typeof(v) = 'string' and btrim(v #>> '{}') = '' then 'null'::jsonb
                                  when jsonb_typeof(v) = 'string' then to_jsonb(btrim(v #>> '{}')) else v end)
    into v_d from jsonb_each(v_d) as e(k, v)
   where k in ('name','phone','area','source','client_type','status','budget','next_follow_up','notes','assigned_to');
  v_d := coalesce(v_d, '{}'::jsonb);
  if v_d ? 'status' and (v_d ->> 'status') is not null
     and (v_d ->> 'status') not in ('new','contacted','site_visit','quotation_sent','negotiation','won','lost') then
    raise exception 'bad status';
  end if;
  if v_d ? 'source' and (v_d ->> 'source') is not null
     and (v_d ->> 'source') not in ('instagram','facebook','whatsapp','referral','field_visit','website','dealer','other') then
    raise exception 'bad source';
  end if;
  if v_d ? 'client_type' and (v_d ->> 'client_type') is not null and (v_d ->> 'client_type') not in ('end_customer','dealer') then
    raise exception 'bad client type';
  end if;
  if v_d ? 'assigned_to' then
    if v_lv < 9 then v_d := v_d - 'assigned_to';
    elsif (v_d ->> 'assigned_to') is not null then
      v_to := lower(v_d ->> 'assigned_to');
      if position('@' in v_to) = 0 then raise exception 'bad email'; end if;
      v_d := v_d || jsonb_build_object('assigned_to', v_to);
    end if;
  end if;
  r := jsonb_populate_record(null::public.sys_l_leads, v_d);

  if p_id is null or p_id = '' then
    if coalesce(btrim(r.name::text), '') = '' then raise exception 'name required'; end if;
    if length(public.sys_crm_digits(r.phone::text)) < 8 then raise exception 'phone required'; end if;
    select l.name::text into v_dup from public.sys_l_leads l
     where public.sys_crm_digits(l.phone::text) = public.sys_crm_digits(r.phone::text) limit 1;
    if v_dup is not null then raise exception 'duplicate phone: %', v_dup; end if;
    if coalesce(r.status::text, 'new') = 'won' then raise exception 'won needs an accepted quotation'; end if;
    insert into public.sys_l_leads (name, phone, area, source, client_type, status, budget, assigned_to, next_follow_up, notes, created_by)
    values (r.name, r.phone, r.area, coalesce(r.source, 'other'), coalesce(r.client_type, 'end_customer'), coalesce(r.status, 'new'),
            r.budget, coalesce(case when v_lv = 9 then r.assigned_to end, v_me), r.next_follow_up, r.notes, v_me)
    returning id into v_id;
    perform public.sys_log('crm.lead.create', 'tuya-suez', v_id::text,
      jsonb_build_object('summary', 'عميل جديد «' || r.name || '»', 'name', r.name));
    return v_id::text;
  end if;

  select to_jsonb(l), public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text) into v_old, v_ok
    from public.sys_l_leads l where l.id::text = p_id for update;
  if v_old is null then raise exception 'lead not found'; end if;
  if not v_ok then raise exception 'not allowed'; end if;
  if v_d ? 'name' and coalesce(btrim(r.name::text), '') = '' then raise exception 'name required'; end if;
  if v_d ? 'phone' and length(public.sys_crm_digits(r.phone::text)) < 8 then raise exception 'phone required'; end if;
  if v_d ? 'phone' and public.sys_crm_digits(r.phone::text) <> public.sys_crm_digits(v_old ->> 'phone') then
    select l.name::text into v_dup from public.sys_l_leads l
     where public.sys_crm_digits(l.phone::text) = public.sys_crm_digits(r.phone::text) and l.id::text <> p_id limit 1;
    if v_dup is not null then raise exception 'duplicate phone: %', v_dup; end if;
  end if;
  if v_d ->> 'status' = 'won' and coalesce(v_old ->> 'status', '') <> 'won'
     and not exists (select 1 from public.sys_l_quotations q where q.lead_id::text = p_id and q.status = 'accepted') then
    raise exception 'won needs an accepted quotation';
  end if;
  update public.sys_l_leads l set
    name           = case when v_d ? 'name' then r.name else l.name end,
    phone          = case when v_d ? 'phone' then r.phone else l.phone end,
    area           = case when v_d ? 'area' then r.area else l.area end,
    source         = case when v_d ? 'source' then coalesce(r.source, l.source) else l.source end,
    client_type    = case when v_d ? 'client_type' then coalesce(r.client_type, l.client_type) else l.client_type end,
    status         = case when v_d ? 'status' then coalesce(r.status, l.status) else l.status end,
    budget         = case when v_d ? 'budget' then r.budget else l.budget end,
    assigned_to    = case when v_d ? 'assigned_to' then r.assigned_to else l.assigned_to end,
    next_follow_up = case when v_d ? 'next_follow_up' then r.next_follow_up else l.next_follow_up end,
    notes          = case when v_d ? 'notes' then r.notes else l.notes end
   where l.id::text = p_id;
  perform public.sys_log('crm.lead.update', 'tuya-suez', p_id,
    jsonb_build_object('summary', 'تعديل عميل «' || coalesce(r.name::text, v_old ->> 'name') || '»',
                       'before', v_old, 'changes', v_d));
  return p_id;
end;
$$;
revoke execute on function public.sys_crm_lead_save(text, jsonb) from public, anon;
grant execute on function public.sys_crm_lead_save(text, jsonb) to authenticated;

-- a follow-up note (+ optional new status / next follow-up date), same as the old CRM's follow-up box
create or replace function public.sys_crm_follow_up(p_lead text, p_note text, p_status text default null, p_next date default null)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_lv   int := public.sys_crm_level();
  v_me   text := public.sys_my_email();
  v_name text;
  v_ok   boolean;
  v_st   text;
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  if length(btrim(coalesce(p_note, ''))) < 2 then raise exception 'note required'; end if;
  select l.name::text, public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text), l.status::text
    into v_name, v_ok, v_st from public.sys_l_leads l where l.id::text = p_lead;
  if v_name is null then raise exception 'lead not found'; end if;
  if not v_ok then raise exception 'not allowed'; end if;
  if nullif(p_status, '') is not null then
    if p_status not in ('new','contacted','site_visit','quotation_sent','negotiation','won','lost') then
      raise exception 'bad status';
    end if;
    if p_status = 'won' and v_st is distinct from 'won'
       and not exists (select 1 from public.sys_l_quotations q where q.lead_id::text = p_lead and q.status = 'accepted') then
      raise exception 'won needs an accepted quotation';
    end if;
  end if;
  insert into public.sys_l_follow_ups (lead_id, note, done_by)
  select l.id, btrim(p_note), v_me from public.sys_l_leads l where l.id::text = p_lead;
  if nullif(p_status, '') is not null or p_next is not null then
    update public.sys_l_leads l set status = coalesce(nullif(p_status, ''), l.status), next_follow_up = coalesce(p_next, l.next_follow_up)
     where l.id::text = p_lead;
  end if;
  perform public.sys_log('crm.followup', 'tuya-suez', p_lead,
    jsonb_build_object('summary', 'متابعة على «' || v_name || '»', 'note', btrim(p_note), 'status', nullif(p_status, ''), 'next', p_next));
end;
$$;
revoke execute on function public.sys_crm_follow_up(text, text, text, date) from public, anon;
grant execute on function public.sys_crm_follow_up(text, text, text, date) to authenticated;

-- admin: give leads to a person (assigned_to := email). p_email null = take the person off (back to «مش متوزّع» if nobody created it)
create or replace function public.sys_crm_assign(p_ids text[], p_email text)
returns int language plpgsql security definer set search_path = '' as $$
declare
  v_to text := nullif(lower(btrim(coalesce(p_email, ''))), '');
  v_n  int;
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  if v_to is not null and position('@' in v_to) = 0 then raise exception 'bad email'; end if;
  perform public.sys_log('crm.assign', 'tuya-suez', v_to,
    jsonb_build_object('summary', 'توزيع ' || coalesce(array_length(p_ids, 1), 0) || ' عميل على ' || coalesce(v_to, 'محدش'),
                       'before', (select jsonb_agg(jsonb_build_object('id', l.id::text, 'assigned_to', l.assigned_to))
                                    from public.sys_l_leads l where l.id::text = any(p_ids))));
  update public.sys_l_leads l set assigned_to = v_to where l.id::text = any(coalesce(p_ids, '{}'));
  get diagnostics v_n = row_count;
  if v_to is not null and v_n > 0 then
    perform public.sys_notify('tuya-suez', array[v_to], public.sys_my_email(), 'crm.assign', 'عملاء جداد ليك — Tuya Suez',
      v_n || ' عميل اتوزّعوا عليك', jsonb_build_object('route', 'clients'));
  end if;
  return v_n;
end;
$$;
revoke execute on function public.sys_crm_assign(text[], text) from public, anon;
grant execute on function public.sys_crm_assign(text[], text) to authenticated;

-- ---------- quotations ----------
create or replace function public.sys_crm_quotes(p_q text default null, p_status text default null)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv int := public.sys_crm_level();
  v_me text := public.sys_my_email();
  v_q  text := nullif(btrim(coalesce(p_q, '')), '');
begin
  if v_lv = 0 then raise exception 'not allowed'; end if;
  return coalesce((select json_agg(x.j order by x.created_at desc) from (
    select q.created_at, json_build_object('id', q.id::text, 'quote_number', q.quote_number, 'quote_date', q.quote_date,
             'client_name', q.client_name, 'lead_id', q.lead_id::text, 'lead_name', l.name, 'total', q.total, 'status', q.status,
             'discount_status', q.discount_status, 'created_by', q.created_by, 'created_by_name', public.sys_name_of(q.created_by::text)) as j
      from public.sys_l_quotations q left join public.sys_l_leads l on l.id::text = q.lead_id::text
     where (v_lv = 9 or lower(coalesce(q.created_by::text, '')) = v_me
            or (v_lv >= 3 and q.discount_status::text = 'pending')
            or (l.id is not null and public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text)))
       and (p_status is null or p_status = '' or q.status::text = p_status
            or (p_status = 'disc_pending' and q.discount_status::text = 'pending'))
       and (v_q is null or coalesce(q.quote_number::text, '') ilike '%' || v_q || '%' or coalesce(q.client_name::text, '') ilike '%' || v_q || '%'
            or coalesce(l.name::text, '') ilike '%' || v_q || '%')
     order by q.created_at desc limit 500) x), '[]'::json);
end;
$$;
revoke execute on function public.sys_crm_quotes(text, text) from public, anon;
grant execute on function public.sys_crm_quotes(text, text) to authenticated;

create or replace function public.sys_crm_quote_get(p_id text)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv int := public.sys_crm_level();
  v_me text := public.sys_my_email();
  v_q  jsonb;
  v_l  record;
begin
  if v_lv = 0 then raise exception 'not allowed'; end if;
  select to_jsonb(q) into v_q from public.sys_l_quotations q where q.id::text = p_id;
  if v_q is null then raise exception 'quotation not found'; end if;
  select l.id::text as id, l.name::text as name, l.phone::text as phone, l.client_type::text as client_type,
         public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text) as ok
    into v_l from public.sys_l_leads l where l.id::text = v_q ->> 'lead_id';
  if not (v_lv = 9 or lower(coalesce(v_q ->> 'created_by', '')) = v_me or coalesce(v_l.ok, false)
          or (v_lv >= 3 and v_q ->> 'discount_status' = 'pending')) then raise exception 'not allowed'; end if;
  return json_build_object(
    'quote', v_q || jsonb_build_object('id', p_id, 'lead_id', v_q ->> 'lead_id'),
    'lead', case when v_l.id is null then null else json_build_object('id', v_l.id, 'name', v_l.name, 'phone', v_l.phone, 'client_type', v_l.client_type) end,
    'items', coalesce((select json_agg(json_build_object('product_id', i.product_id::text, 'name', i.name, 'description', i.description,
               'room', i.room, 'qty', i.qty, 'unit_price', i.unit_price, 'discount_pct', i.discount_pct,
               'image_url', p.image_url) order by i.sort_order)
               from public.sys_l_quotation_items i left join public.sys_l_products p on p.id::text = i.product_id::text
              where i.quotation_id::text = p_id), '[]'::json),
    'can_edit', v_lv = 9 or (v_lv >= 2 and v_q ->> 'status' = 'draft'),
    'can_review', v_lv >= 3
  );
end;
$$;
revoke execute on function public.sys_crm_quote_get(text) from public, anon;
grant execute on function public.sys_crm_quote_get(text) to authenticated;

-- the catalog for the quote picker: only the columns the old CRM shows sales (no cost / supplier)
create or replace function public.sys_crm_products()
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if public.sys_crm_level() < 1 then raise exception 'not allowed'; end if;
  return coalesce((select json_agg(json_build_object('id', p.id::text, 'code', p.code, 'name', p.name, 'description', p.description,
           'category', p.category, 'brand', p.brand, 'end_user_price', p.end_user_price, 'dealer_price', p.dealer_price,
           'image_url', p.image_url) order by p.category, p.name)
      from public.sys_l_products p where coalesce(p.active, true)), '[]'::json);
end;
$$;
revoke execute on function public.sys_crm_products() from public, anon;
grant execute on function public.sys_crm_products() to authenticated;

-- add (p_id null, p_lead required) or edit a quotation with its lines. Prices / discounts / totals are checked and
-- worked out here (the page can't send its own total). p_head keys: client_name, client_type, quote_date, valid_until,
-- notes, terms, install_pct, discount_pct, status (admin only: any; others: draft).
-- p_items: [{product_id, name, description, room, qty, unit_price, discount_pct}]
create or replace function public.sys_crm_quote_save(p_id text, p_lead text, p_head jsonb, p_items jsonb)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_lv     int := public.sys_crm_level();
  v_me     text := public.sys_my_email();
  v_admin  boolean := public.sys_crm_level() = 9;
  v_fp     boolean := false;
  v_fd     boolean := false;
  v_h      jsonb := coalesce(p_head, '{}'::jsonb);
  v_old    jsonb;
  v_lead   record;
  v_type   text;
  v_items  jsonb := '[]'::jsonb;
  it       jsonb;
  v_p      record;
  v_price  numeric;
  v_qty    numeric;
  v_dp     numeric;
  v_gross  numeric := 0;
  v_sub    numeric := 0;
  v_ipct   numeric;
  v_inst   numeric;
  v_tdp    numeric;
  v_disc   numeric;
  v_total  numeric;
  v_need   boolean;
  v_dstat  text;
  v_status text;
  v_qid    public.sys_l_quotations.id%type;
  v_num    text;
  n        int := 0;
  hr       public.sys_l_quotations%rowtype;
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  begin
    select coalesce(s.free_price, false), coalesce(s.free_discount, false) into v_fp, v_fd from public.sys_l_app_settings s where s.id = 1;
  exception when others then v_fp := false; v_fd := false;
  end;
  v_fp := coalesce(v_fp, false) or v_admin; v_fd := coalesce(v_fd, false) or v_admin;

  if p_id is not null and p_id <> '' then
    select to_jsonb(q) into v_old from public.sys_l_quotations q where q.id::text = p_id for update;
    if v_old is null then raise exception 'quotation not found'; end if;
    p_lead := v_old ->> 'lead_id';
    if not v_admin and v_old ->> 'status' <> 'draft' then raise exception 'quote is locked'; end if;
  end if;
  select l.id::text as id, l.name::text as name, l.client_type::text as client_type,
         public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text) as ok
    into v_lead from public.sys_l_leads l where l.id::text = p_lead;
  if v_lead.id is null then raise exception 'a quotation needs a client'; end if;
  if not (v_lead.ok or (v_old is not null and lower(coalesce(v_old ->> 'created_by', '')) = v_me)) then raise exception 'not allowed'; end if;

  v_type := coalesce(nullif(v_h ->> 'client_type', ''), case when v_lead.client_type = 'dealer' then 'dealer' else 'end_customer' end);
  if v_type not in ('end_customer','dealer') then raise exception 'bad client type'; end if;
  v_status := coalesce(nullif(v_h ->> 'status', ''), v_old ->> 'status', 'draft');
  if v_status not in ('draft','sent','accepted','rejected') then raise exception 'bad status'; end if;
  if not v_admin then v_status := 'draft'; end if;

  if jsonb_typeof(coalesce(p_items, 'null'::jsonb)) <> 'array' then raise exception 'add at least one line'; end if;
  for it in select value from jsonb_array_elements(p_items) loop
    if coalesce(btrim(it ->> 'name'), '') = '' then continue; end if;
    v_qty := nullif(it ->> 'qty', '')::numeric;
    if v_qty is null or v_qty <= 0 then raise exception 'qty must be more than zero'; end if;
    v_dp := least(greatest(coalesce(nullif(it ->> 'discount_pct', '')::numeric, 0), 0), 100);
    if not v_fd and v_dp not in (0, 10, 20, 30, 40) then raise exception 'discount not allowed'; end if;
    v_price := greatest(coalesce(nullif(it ->> 'unit_price', '')::numeric, 0), 0);
    if nullif(it ->> 'product_id', '') is not null then
      select p.end_user_price::numeric as eu, p.dealer_price::numeric as dl into v_p
        from public.sys_l_products p where p.id::text = it ->> 'product_id';
      if not found then raise exception 'product not found'; end if;
      if not v_fp then v_price := coalesce(case when v_type = 'dealer' then coalesce(v_p.dl, v_p.eu) else v_p.eu end, 0); end if;
    end if;
    v_gross := v_gross + v_qty * v_price;
    v_sub := round(v_sub + v_qty * v_price * (1 - v_dp / 100), 2);
    v_items := v_items || jsonb_build_array(jsonb_build_object(
      'product_id', nullif(it ->> 'product_id', ''), 'name', btrim(it ->> 'name'), 'description', nullif(btrim(coalesce(it ->> 'description', '')), ''),
      'room', nullif(btrim(coalesce(it ->> 'room', '')), ''), 'qty', v_qty, 'unit_price', v_price, 'discount_pct', v_dp, 'sort_order', n));
    n := n + 1;
  end loop;
  if n = 0 then raise exception 'add at least one line'; end if;

  v_ipct := least(greatest(coalesce(nullif(v_h ->> 'install_pct', '')::numeric, 0), 0), 100);
  v_tdp  := least(greatest(coalesce(nullif(v_h ->> 'discount_pct', '')::numeric, 0), 0), 100);
  if not v_fd and v_tdp not in (0, 10, 20, 30, 40) then raise exception 'discount not allowed'; end if;
  v_inst  := round(v_sub * v_ipct / 100);
  v_disc  := round((v_sub + v_inst) * v_tdp / 100);
  v_total := round(v_sub + v_inst - v_disc, 2);
  -- same rule as the old CRM: approval only when the overall discount (lines + whole quote) is above 30%
  v_need := case when v_gross <= 0 then v_tdp > 30 else 1 - v_sub * (1 - v_tdp / 100) / v_gross > 0.3001 end;
  v_dstat := case
    when not v_need then 'none'
    when v_admin then coalesce(v_old ->> 'discount_status', 'none')
    when v_old ->> 'discount_status' = 'approved' and (v_old ->> 'total')::numeric = v_total
         and (v_old ->> 'discount_amount')::numeric = v_disc and (v_old ->> 'subtotal')::numeric = v_sub then 'approved'
    when v_old ->> 'discount_status' = 'pending' and (v_old ->> 'total')::numeric = v_total then 'pending'
    else 'none' end;

  hr := jsonb_populate_record(null::public.sys_l_quotations, jsonb_build_object(
    'client_name', coalesce(nullif(btrim(coalesce(v_h ->> 'client_name', '')), ''), v_lead.name),
    'client_type', v_type, 'quote_date', coalesce(nullif(v_h ->> 'quote_date', ''), to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD')),
    'valid_until', nullif(v_h ->> 'valid_until', ''), 'status', v_status,
    'subtotal', v_sub, 'install_pct', v_ipct, 'install_amount', v_inst, 'discount_pct', v_tdp, 'discount_amount', v_disc, 'total', v_total,
    'notes', nullif(btrim(coalesce(v_h ->> 'notes', '')), ''), 'terms', nullif(btrim(coalesce(v_h ->> 'terms', '')), '')));

  if v_old is null then
    insert into public.sys_l_quotations (lead_id, client_name, client_type, quote_date, valid_until, status, subtotal, install_pct,
                                   install_amount, discount_pct, discount_amount, total, notes, terms, created_by)
    select l.id, hr.client_name, hr.client_type, hr.quote_date, hr.valid_until, hr.status, hr.subtotal, hr.install_pct,
           hr.install_amount, hr.discount_pct, hr.discount_amount, hr.total, hr.notes, hr.terms, v_me
      from public.sys_l_leads l where l.id::text = p_lead
    returning id into v_qid;
  else
    update public.sys_l_quotations q set client_name = hr.client_name, client_type = hr.client_type, quote_date = hr.quote_date,
           valid_until = hr.valid_until, status = hr.status, subtotal = hr.subtotal, install_pct = hr.install_pct,
           install_amount = hr.install_amount, discount_pct = hr.discount_pct, discount_amount = hr.discount_amount,
           total = hr.total, notes = hr.notes, terms = hr.terms
     where q.id::text = p_id returning q.id into v_qid;
    -- keep the old lines in the audit before they are replaced (the old CRM's replace_quotation_items does the same swap)
    perform public.sys_log('crm.quote.lines_replaced', 'tuya-suez', p_id, jsonb_build_object('summary', 'بنود العرض القديمة',
      'old_lines', (select jsonb_agg(to_jsonb(i)) from public.sys_l_quotation_items i where i.quotation_id::text = p_id)));
    delete from public.sys_l_quotation_items i where i.quotation_id = v_qid;
  end if;
  insert into public.sys_l_quotation_items (quotation_id, product_id, name, description, room, qty, unit_price, discount_pct, sort_order)
  select v_qid, x.product_id, x.name, x.description, x.room, x.qty, x.unit_price, x.discount_pct, x.sort_order
    from jsonb_populate_recordset(null::public.sys_l_quotation_items, v_items) x;
  update public.sys_l_quotations q set discount_status = v_dstat where q.id = v_qid and q.discount_status is distinct from v_dstat;
  select q.quote_number::text, q.discount_status::text into v_num, v_dstat from public.sys_l_quotations q where q.id = v_qid;
  perform public.sys_log(case when v_old is null then 'crm.quote.create' else 'crm.quote.update' end, 'tuya-suez', v_qid::text,
    jsonb_build_object('summary', case when v_old is null then 'عرض سعر جديد ' else 'تعديل عرض سعر ' end || coalesce(v_num, '')
                                  || ' لـ «' || v_lead.name || '» — ' || v_total || ' ج',
                       'total', v_total, 'lead', p_lead, 'before', v_old));
  return json_build_object('id', v_qid::text, 'quote_number', v_num, 'total', v_total, 'subtotal', v_sub,
                            'install_amount', v_inst, 'discount_amount', v_disc, 'discount_status', v_dstat, 'needs_approval', v_need);
end;
$$;
revoke execute on function public.sys_crm_quote_save(text, text, jsonb, jsonb) from public, anon;
grant execute on function public.sys_crm_quote_save(text, text, jsonb, jsonb) to authenticated;

-- discount approval: p_action 'request' (owner, edit) | 'approve' / 'reject' (admin or sales=approve)
create or replace function public.sys_crm_quote_discount(p_id text, p_action text, p_note text default null)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_lv  int := public.sys_crm_level();
  v_me  text := public.sys_my_email();
  v_q   record;
  v_ok  boolean;
begin
  select q.id::text as id, q.quote_number::text as num, q.created_by::text as created_by, q.status::text as status,
         q.discount_status::text as dstat,
         l.created_by::text as lc, l.assigned_to::text as la, l.name::text as lname
    into v_q from public.sys_l_quotations q left join public.sys_l_leads l on l.id::text = q.lead_id::text where q.id::text = p_id;
  if v_q.id is null then raise exception 'quotation not found'; end if;
  v_ok := v_lv = 9 or lower(coalesce(v_q.created_by, '')) = v_me or public.sys_crm_lead_visible(v_q.lc, v_q.la)
          or (v_lv >= 3 and v_q.dstat = 'pending' and p_action in ('approve','reject'));
  if not v_ok or v_lv < 2 then raise exception 'not allowed'; end if;
  if p_action = 'request' then
    update public.sys_l_quotations q set discount_status = 'pending', discount_requested_by = v_me, discount_requested_at = now(), discount_note = null
     where q.id::text = p_id;
    perform public.sys_notify('tuya-suez', public.sys_recipients('tuya-suez', 'sales', 'approve'), v_me, 'crm.discount', 'خصم مستني موافقتك — Tuya Suez',
      public.sys_name_of(v_me) || ' طالب موافقة على خصم في العرض ' || coalesce(v_q.num, '') || ' («' || coalesce(v_q.lname, '') || '»)',
      jsonb_build_object('route', 'quote/' || p_id));
  elsif p_action in ('approve','reject') then
    if v_lv < 3 then raise exception 'not allowed'; end if;
    if p_action = 'reject' and length(btrim(coalesce(p_note, ''))) = 0 then raise exception 'reason required'; end if;
    update public.sys_l_quotations q set discount_status = case when p_action = 'approve' then 'approved' else 'rejected' end,
           discount_note = nullif(btrim(coalesce(p_note, '')), '')
     where q.id::text = p_id;
    perform public.sys_notify('tuya-suez', array[lower(coalesce(v_q.created_by, ''))], v_me, 'crm.discount',
      case when p_action = 'approve' then 'الخصم اتوافق عليه' else 'الخصم اترفض' end,
      'العرض ' || coalesce(v_q.num, '') || coalesce(' — ' || nullif(btrim(coalesce(p_note, '')), ''), ''), jsonb_build_object('route', 'quote/' || p_id));
  else
    raise exception 'bad action';
  end if;
  perform public.sys_log('crm.quote.discount', 'tuya-suez', p_id, jsonb_build_object('summary',
    case p_action when 'request' then 'طلب موافقة خصم' when 'approve' then 'موافقة على خصم' else 'رفض خصم' end || ' — العرض ' || coalesce(v_q.num, ''),
    'note', p_note));
  return case p_action when 'request' then 'pending' when 'approve' then 'approved' else 'rejected' end;
end;
$$;
revoke execute on function public.sys_crm_quote_discount(text, text, text) from public, anon;
grant execute on function public.sys_crm_quote_discount(text, text, text) to authenticated;

-- status: 'sent' when the PDF goes out (refused while a discount above 30% is not approved), 'accepted' / 'rejected' by the owner
create or replace function public.sys_crm_quote_set_status(p_id text, p_status text)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_lv  int := public.sys_crm_level();
  v_me  text := public.sys_my_email();
  v_q   jsonb;
  v_l   record;
  v_gross numeric;
  v_need boolean;
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  if p_status not in ('sent','accepted','rejected','draft') then raise exception 'bad status'; end if;
  select to_jsonb(q) into v_q from public.sys_l_quotations q where q.id::text = p_id for update;
  if v_q is null then raise exception 'quotation not found'; end if;
  select l.name::text as name, public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text) as ok
    into v_l from public.sys_l_leads l where l.id::text = v_q ->> 'lead_id';
  if not (v_lv = 9 or lower(coalesce(v_q ->> 'created_by', '')) = v_me or coalesce(v_l.ok, false)) then raise exception 'not allowed'; end if;
  if p_status = 'draft' and v_lv < 9 then raise exception 'not allowed'; end if;
  if p_status = v_q ->> 'status' then return p_status; end if;
  if p_status = 'sent' and v_lv < 9 then
    select coalesce(sum(i.qty * i.unit_price), 0) into v_gross from public.sys_l_quotation_items i where i.quotation_id::text = p_id;
    v_need := case when v_gross <= 0 then (v_q ->> 'discount_pct')::numeric > 30
                   else 1 - (v_q ->> 'subtotal')::numeric * (1 - coalesce((v_q ->> 'discount_pct')::numeric, 0) / 100) / v_gross > 0.3001 end;
    if v_need and coalesce(v_q ->> 'discount_status', '') <> 'approved' then raise exception 'discount needs approval'; end if;
  end if;
  update public.sys_l_quotations q set status = p_status where q.id::text = p_id;
  perform public.sys_log('crm.quote.status', 'tuya-suez', p_id, jsonb_build_object('summary',
    'العرض ' || coalesce(v_q ->> 'quote_number', '') || ' بقى ' ||
    case p_status when 'sent' then 'اتبعت' when 'accepted' then 'اتقبل' when 'rejected' then 'اترفض' else 'مسودة' end
    || ' («' || coalesce(v_l.name, '') || '»)', 'from', v_q ->> 'status', 'to', p_status));
  return p_status;
end;
$$;
revoke execute on function public.sys_crm_quote_set_status(text, text) from public, anon;
grant execute on function public.sys_crm_quote_set_status(text, text) to authenticated;

-- open tasks from the old CRM (public.sys_l_tasks) that are on me — read only (they are closed from the old CRM for now)
create or replace function public.sys_crm_my_old_tasks()
returns json language plpgsql stable security definer set search_path = '' as $$
declare v_out json := '[]'::json;
begin
  if public.sys_crm_level() = 0 then raise exception 'not allowed'; end if;
  begin
    select coalesce(json_agg(json_build_object('id', t.id::text, 'lead_id', t.lead_id::text, 'lead_name', l.name, 'type', t.type,
             'title', t.title, 'due_at', t.due_at) order by t.due_at nulls last), '[]'::json) into v_out
      from public.sys_l_tasks t left join public.sys_l_leads l on l.id::text = t.lead_id::text
     where t.status = 'open' and public.sys_crm_owner_email(t.assigned_to::text) = public.sys_my_email();
  exception when undefined_table or undefined_column then v_out := '[]'::json;
  end;
  return v_out;
end;
$$;
revoke execute on function public.sys_crm_my_old_tasks() from public, anon;
grant execute on function public.sys_crm_my_old_tasks() to authenticated;

-- admin: whose is what — per email: leads, quotations, follow-ups, open old tasks; plus the «مش متوزّع» line (email null)
create or replace function public.sys_crm_ownership()
returns table (email text, name text, leads bigint, quotations bigint, follow_ups bigint, open_tasks bigint, has_account boolean)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return query
  with lo as (
    select coalesce(public.sys_crm_owner_email(l.assigned_to::text), nullif(lower(btrim(coalesce(l.created_by::text, ''))), '')) as e
      from public.sys_l_leads l
  ), qo as (
    select coalesce(nullif(lower(btrim(coalesce(q.created_by::text, ''))), ''),
                    public.sys_crm_owner_email(l.assigned_to::text), nullif(lower(btrim(coalesce(l.created_by::text, ''))), '')) as e
      from public.sys_l_quotations q left join public.sys_l_leads l on l.id::text = q.lead_id::text
  ), fo as (
    select nullif(lower(btrim(coalesce(u.done_by::text, ''))), '') as e from public.sys_l_follow_ups u
  ), tko as (
    select public.sys_crm_owner_email(t.assigned_to::text) as e from public.sys_l_tasks t where t.status = 'open'
  ), al as (
    select e from lo union select e from qo union select e from fo union select e from tko
  )
  select a.e, case when a.e is null then 'مش متوزّع' else public.sys_name_of(a.e) end,
         (select count(*) from lo where lo.e is not distinct from a.e),
         (select count(*) from qo where qo.e is not distinct from a.e),
         (select count(*) from fo where fo.e is not distinct from a.e),
         (select count(*) from tko where tko.e is not distinct from a.e),
         case when a.e is null then null else exists (select 1 from auth.users u where lower(u.email) = a.e) end
    from (select distinct e from al) a
   order by a.e nulls last;
end;
$$;
revoke execute on function public.sys_crm_ownership() from public, anon;
grant execute on function public.sys_crm_ownership() to authenticated;

-- ---------- admin: permission templates + new sign-ups ----------
-- p_template: sales = sales edit + tasks edit | tech = tasks edit + inventory view | ops = every module edit
-- applies exactly the template on that company (modules outside the template are taken off)
create or replace function public.sys_apply_template(p_company text, p_email text, p_template text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_e   text := lower(btrim(coalesce(p_email, '')));
  v_set jsonb;
  m     text;
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  if v_e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'bad email'; end if;
  if not exists (select 1 from public.sys_companies c where c.id = p_company and c.active) then raise exception 'bad company'; end if;
  v_set := case p_template
    when 'sales' then '{"sales":"edit","tasks":"edit"}'::jsonb
    when 'tech'  then '{"tasks":"edit","inventory":"view"}'::jsonb
    when 'ops'   then '{"users":"edit","tasks":"edit","inventory":"edit","sales":"edit","purchasing":"edit","accounts":"edit","projects":"edit","hr":"edit","reports":"edit"}'::jsonb
    else null end;
  if v_set is null then raise exception 'bad template'; end if;
  foreach m in array array['users','tasks','inventory','sales','purchasing','accounts','projects','hr','reports'] loop
    if v_set ? m then
      insert into public.sys_permissions (company, email, module, level, granted_by)
      values (p_company, v_e, m, v_set ->> m, public.sys_my_email())
      on conflict (company, email, module) do update set level = excluded.level, granted_by = excluded.granted_by, granted_at = now();
    else
      delete from public.sys_permissions p where p.company = p_company and p.email = v_e and p.module = m;
    end if;
  end loop;
  perform public.sys_log('permission.template', p_company, v_e, jsonb_build_object('template', p_template, 'set', v_set));
end;
$$;
revoke execute on function public.sys_apply_template(text, text, text) from public, anon;
grant execute on function public.sys_apply_template(text, text, text) to authenticated;

-- accounts that signed up but have no permission yet (so Abdallah can give them a template in one tap)
create or replace function public.sys_pending_signups()
returns table (email text, name text, created_at timestamptz, confirmed boolean)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return query
    select lower(u.email::text), public.sys_name_of(lower(u.email::text)), u.created_at, u.email_confirmed_at is not null
      from auth.users u
     where u.email is not null
       and u.raw_user_meta_data ->> 'app' = 'tuya-suez-system'
       and not exists (select 1 from public.sys_permissions p where p.email = lower(u.email::text))
       and not exists (select 1 from public.sys_admins a where a.email = lower(u.email::text))
     order by u.created_at desc limit 50;
end;
$$;
revoke execute on function public.sys_pending_signups() from public, anon;
grant execute on function public.sys_pending_signups() to authenticated;

-- ---------- «مين عمل إيه»: same as 115 + the CRM and template lines ----------
create or replace function public.sys_activity_list(p_limit int default 100)
returns table (at timestamptz, actor text, company text, module text, action text, summary text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_me    text := public.sys_my_email();
  v_admin boolean;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  return query
    with base as (
      select a.id, a.at, a.actor, a.company, a.action, a.target, a.details,
             case when a.action in ('admin.set','permission.set','permission.template') then 'users'
                  when a.action like 'task.%' then 'tasks'
                  when a.action like 'crm.%' then 'sales'
                  else 'inventory' end as module
        from public.sys_audit a
       where a.action <> 'crm.quote.lines_replaced'
    ), vis as (
      select b.* from base b
       where v_admin
          or (b.module = 'inventory' and b.company is not null and public.sys_can(b.company, 'inventory', 'view'))
          or (b.module = 'tasks' and b.company is not null and public.sys_can(b.company, 'tasks', 'approve'))
          or (b.module = 'sales' and b.actor = v_me)
          or (b.module = 'users' and b.target = v_me)
       order by b.at desc, b.id desc
       limit greatest(1, least(coalesce(p_limit, 100), 1000))
    )
    select v.at, v.actor, v.company, v.module, v.action,
           case
             when v.action = 'admin.set' then v.target || case when (v.details ->> 'on')::boolean then ' بقى مدير' else ' اتشال من المديرين' end
             when v.action = 'permission.set' then v.target || ': ' || coalesce(v.details ->> 'module', '')
                  || case when v.details ->> 'level' is null then ' — اتشالت الصلاحية' else ' — ' || (v.details ->> 'level') end
             when v.action = 'permission.template' then v.target || ': قالب «' ||
                  case v.details ->> 'template' when 'sales' then 'مبيعات' when 'tech' then 'فني' when 'ops' then 'مدير تشغيل' else coalesce(v.details ->> 'template', '') end || '»'
             when v.action = 'stock.in'  then 'وارد ' || (v.details ->> 'qty') || ' من «' || coalesce(it.name, '؟') || '»'
             when v.action = 'stock.out' then 'صادر ' || (v.details ->> 'qty') || ' من «' || coalesce(it.name, '؟') || '»'
             when v.action = 'stock.transfer' then 'تحويل ' || (v.details ->> 'qty') || ' من «' || coalesce(it.name, '؟') || '»'
             when v.action = 'item.save' then case when (v.details ->> 'created')::boolean then 'صنف جديد «' else 'تعديل صنف «' end || coalesce(v.details ->> 'name', '') || '»'
             when v.action = 'warehouse.save' then case when (v.details ->> 'created')::boolean then 'مخزن جديد «' else 'تعديل مخزن «' end || coalesce(v.details ->> 'name', '') || '»'
             when v.action = 'count.start' then 'فتح جرد'
             when v.action = 'count.post' then 'رحّل جرد (' || coalesce(v.details ->> 'adjusted', '0') || ' تسوية من ' || coalesce(v.details ->> 'lines', '0') || ' سطر)'
             when v.action = 'legacy.import' then 'استيراد المخزون القديم (' || coalesce(v.details ->> 'imported', '0') || ' صنف)'
             when v.action like 'task.%' then coalesce(v.details ->> 'summary', v.action) || ' — «' || coalesce(v.details ->> 'title', '') || '»'
             when v.action like 'crm.%' then coalesce(v.details ->> 'summary', v.action)
             else v.action
           end
      from vis v
      left join public.sys_items it on it.id::text = v.target and v.action like 'stock.%'
     order by v.at desc, v.id desc;
end;
$$;
revoke execute on function public.sys_activity_list(int) from public, anon;
grant execute on function public.sys_activity_list(int) to authenticated;



-- ---------------------------------------------------------------------------------------
-- تقرير «مين صاحب إيه» (للقراية بس — مفيش تعديل). من جوه السيستم: شاشة الأدمن ← «مين صاحب إيه» (sys_crm_ownership).
-- أو في الـ SQL editor بعد الـ Run:
--   with lo as (select coalesce(public.sys_crm_owner_email(l.assigned_to::text), nullif(lower(btrim(coalesce(l.created_by::text,''))),'')) e
--                 from public.sys_l_leads l),
--        qo as (select coalesce(nullif(lower(btrim(coalesce(q.created_by::text,''))),''), public.sys_crm_owner_email(l.assigned_to::text),
--                               nullif(lower(btrim(coalesce(l.created_by::text,''))),'')) e
--                 from public.sys_l_quotations q left join public.sys_l_leads l on l.id::text = q.lead_id::text)
--   select coalesce(a.e, 'مش متوزّع') as owner,
--          (select count(*) from lo where lo.e is not distinct from a.e) as leads,
--          (select count(*) from qo where qo.e is not distinct from a.e) as quotations
--     from (select e from lo union select e from qo) a order by 2 desc;

-- #####################################################################################
-- ## from AIX migration 118_sys_purchases.sql
-- #####################################################################################
-- =====================================================================================
-- 0) موديول «installs»
-- =====================================================================================
do $$
declare c record;
begin
  for c in select con.conname from pg_catalog.pg_constraint con
            where con.conrelid = 'public.sys_permissions'::regclass and con.contype = 'c'
              and pg_catalog.pg_get_constraintdef(con.oid) like '%purchasing%'
              and pg_catalog.pg_get_constraintdef(con.oid) not like '%installs%'
  loop
    execute format('alter table public.sys_permissions drop constraint %I', c.conname);
  end loop;
  if not exists (select 1 from pg_catalog.pg_constraint con
                  where con.conrelid = 'public.sys_permissions'::regclass and con.contype = 'c'
                    and pg_catalog.pg_get_constraintdef(con.oid) like '%installs%') then
    alter table public.sys_permissions add constraint sys_permissions_module_check
      check (module in ('users','tasks','inventory','sales','purchasing','accounts','projects','hr','reports','installs'));
  end if;
end $$;

create or replace function public.sys_valid_module(p_module text)
returns boolean language sql immutable set search_path = '' as $$
  select coalesce(p_module in ('users','tasks','inventory','sales','purchasing','accounts','projects','hr','reports','installs'), false);
$$;
revoke execute on function public.sys_valid_module(text) from public, anon, authenticated;

-- same as 114 + 'installs' in the admin's list
create or replace function public.sys_me()
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_admin boolean;
  v_comps json;
  v_perms jsonb;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  if v_admin then
    select coalesce(json_agg(json_build_object('id', c.id, 'name', c.name) order by c.is_main desc, c.name), '[]'::json)
      into v_comps from public.sys_companies c where c.active;
    select coalesce(jsonb_object_agg(c.id, (select jsonb_object_agg(m, 'approve')
             from unnest(array['users','tasks','inventory','sales','purchasing','accounts','projects','hr','reports','installs']) as m)), '{}'::jsonb)
      into v_perms from public.sys_companies c where c.active;
  else
    select coalesce(json_agg(json_build_object('id', c.id, 'name', c.name) order by c.is_main desc, c.name), '[]'::json)
      into v_comps from public.sys_companies c
     where c.active and exists (select 1 from public.sys_permissions p where p.company = c.id and p.email = v_me);
    select coalesce(jsonb_object_agg(x.company, x.m), '{}'::jsonb) into v_perms
      from (select p.company, jsonb_object_agg(p.module, p.level) as m
              from public.sys_permissions p join public.sys_companies c on c.id = p.company and c.active
             where p.email = v_me group by p.company) x;
  end if;
  return json_build_object('email', v_me, 'name', public.sys_name_of(v_me), 'is_admin', v_admin,
                           'companies', v_comps, 'perms', v_perms);
end;
$$;
revoke execute on function public.sys_me() from public, anon;
grant execute on function public.sys_me() to authenticated;

-- same as 117 + installs (tech: installs edit, ops: installs edit)
create or replace function public.sys_apply_template(p_company text, p_email text, p_template text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_e   text := lower(btrim(coalesce(p_email, '')));
  v_set jsonb;
  m     text;
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  if v_e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'bad email'; end if;
  if not exists (select 1 from public.sys_companies c where c.id = p_company and c.active) then raise exception 'bad company'; end if;
  v_set := case p_template
    when 'sales' then '{"sales":"edit","tasks":"edit"}'::jsonb
    when 'tech'  then '{"tasks":"edit","inventory":"view","installs":"edit"}'::jsonb
    when 'ops'   then '{"users":"edit","tasks":"edit","inventory":"edit","sales":"edit","purchasing":"edit","accounts":"edit","projects":"edit","hr":"edit","reports":"edit","installs":"edit"}'::jsonb
    else null end;
  if v_set is null then raise exception 'bad template'; end if;
  foreach m in array array['users','tasks','inventory','sales','purchasing','accounts','projects','hr','reports','installs'] loop
    if v_set ? m then
      insert into public.sys_permissions (company, email, module, level, granted_by)
      values (p_company, v_e, m, v_set ->> m, public.sys_my_email())
      on conflict (company, email, module) do update set level = excluded.level, granted_by = excluded.granted_by, granted_at = now();
    else
      delete from public.sys_permissions p where p.company = p_company and p.email = v_e and p.module = m;
    end if;
  end loop;
  perform public.sys_log('permission.template', p_company, v_e, jsonb_build_object('template', p_template, 'set', v_set));
end;
$$;
revoke execute on function public.sys_apply_template(text, text, text) from public, anon;
grant execute on function public.sys_apply_template(text, text, text) to authenticated;

-- my level in a module: 0 none, 1 view, 2 edit, 3 approve; admins = 9
create or replace function public.sys_lvl(p_company text, p_module text)
returns int language plpgsql stable security definer set search_path = '' as $$
declare v_me text := public.sys_my_email();
begin
  if v_me = '' then return 0; end if;
  if not exists (select 1 from public.sys_companies c where c.id = p_company and c.active) then return 0; end if;
  if public.sys_is_admin() then return 9; end if;
  return coalesce((select public.sys_rank(p.level) from public.sys_permissions p
                    where p.company = p_company and p.email = v_me and p.module = p_module), 0);
end;
$$;
revoke execute on function public.sys_lvl(text, text) from public, anon, authenticated;

-- =====================================================================================
-- 1) tables
-- =====================================================================================
create table if not exists public.sys_suppliers (
  id         uuid primary key default gen_random_uuid(),
  company    text not null references public.sys_companies(id),
  name       text not null check (btrim(name) <> ''),
  phone      text,
  notes      text,
  active     boolean not null default true,
  created_by text,
  created_at timestamptz not null default now()
);
create unique index if not exists sys_suppliers_company_name_key on public.sys_suppliers (company, lower(btrim(name)));

create sequence if not exists public.sys_purchase_no_seq;
create table if not exists public.sys_purchases (
  id            uuid primary key default gen_random_uuid(),
  company       text not null references public.sys_companies(id),
  number        text not null unique,
  supplier_id   uuid not null references public.sys_suppliers(id),
  purchase_date date not null default (now() at time zone 'Africa/Cairo')::date,
  invoice_ref   text,                                   -- رقم فاتورة المورد (اختياري)
  subtotal      numeric not null default 0 check (subtotal >= 0),
  shipping      numeric not null default 0 check (shipping >= 0),
  total         numeric not null default 0 check (total >= 0),
  paid          numeric not null default 0 check (paid >= 0),
  status        text not null default 'open' check (status in ('open','cancelled')),
  cancel_reason text,
  received_at   timestamptz,                            -- null = لسه ما اتستلمش
  received_by   text,
  warehouse_id  uuid references public.sys_warehouses(id),
  notes         text,
  created_by    text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  check (paid <= total)
);
create index if not exists sys_purchases_company_idx on public.sys_purchases (company, purchase_date desc);
create index if not exists sys_purchases_supplier_idx on public.sys_purchases (supplier_id);

create table if not exists public.sys_purchase_lines (
  id          uuid primary key default gen_random_uuid(),
  purchase_id uuid not null references public.sys_purchases(id) on delete cascade,
  item_id     uuid not null references public.sys_items(id),
  name        text not null,
  qty         numeric not null check (qty > 0),
  unit_price  numeric not null default 0 check (unit_price >= 0),
  line_total  numeric not null default 0,
  sort_order  int not null default 0
);
create index if not exists sys_purchase_lines_purchase_idx on public.sys_purchase_lines (purchase_id);
create index if not exists sys_purchase_lines_item_idx on public.sys_purchase_lines (item_id);

create sequence if not exists public.sys_sale_no_seq;
create table if not exists public.sys_sales_orders (
  id            uuid primary key default gen_random_uuid(),
  company       text not null default 'tuya-suez' references public.sys_companies(id),
  number        text not null unique,
  quotation_id  text not null unique,                   -- public.sys_l_quotations.id (as text): one sale per quotation
  quote_number  text,
  lead_id       text,                                   -- public.sys_l_leads.id (as text)
  client_name   text,
  client_phone  text,
  items         jsonb not null default '[]'::jsonb,     -- snapshot of the quotation lines on the day of the sale
  total         numeric not null check (total >= 0),
  paid          numeric not null default 0 check (paid >= 0),
  status        text not null default 'open' check (status in ('open','paid','cancelled')),
  cancel_reason text,
  notes         text,
  created_by    text,
  created_at    timestamptz not null default now(),
  updated_at    timestamptz not null default now(),
  check (paid <= total)
);
create index if not exists sys_sales_orders_created_idx on public.sys_sales_orders (created_at desc);
create index if not exists sys_sales_orders_lead_idx on public.sys_sales_orders (lead_id);

create table if not exists public.sys_sales_payments (
  id         uuid primary key default gen_random_uuid(),
  order_id   uuid not null references public.sys_sales_orders(id),
  amount     numeric not null check (amount <> 0),      -- سالب = تصحيح (الأدمن بس)
  method     text not null default 'cash' check (method in ('cash','transfer','instapay','wallet','cheque','other')),
  paid_on    date not null default (now() at time zone 'Africa/Cairo')::date,
  note       text,
  by_email   text,
  created_at timestamptz not null default now()
);
create index if not exists sys_sales_payments_order_idx on public.sys_sales_payments (order_id, created_at);

alter table public.sys_suppliers      enable row level security;
alter table public.sys_purchases      enable row level security;
alter table public.sys_purchase_lines enable row level security;
alter table public.sys_sales_orders   enable row level security;
alter table public.sys_sales_payments enable row level security;
revoke all on public.sys_suppliers, public.sys_purchases, public.sys_purchase_lines, public.sys_sales_orders, public.sys_sales_payments
  from anon, authenticated;
revoke all on sequence public.sys_purchase_no_seq, public.sys_sale_no_seq from anon, authenticated;

-- =====================================================================================
-- 2) التركيبات — on the old tables (installations, installation_items, installation_photos), nothing altered
-- =====================================================================================
-- p_status: null/'' = all | 'today' | pending | in_progress | done | cancelled
create or replace function public.sys_inst_list(p_q text default null, p_status text default null)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv    int := public.sys_lvl('tuya-suez', 'installs');
  v_q     text := nullif(btrim(coalesce(p_q, '')), '');
  v_st    text := nullif(btrim(coalesce(p_status, '')), '');
  v_today text := to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD');
  v_out   json;
begin
  if v_lv = 0 then raise exception 'not allowed'; end if;
  with f as (
    select i.* from public.sys_l_installations i
     where v_q is null
        or coalesce(i.customer_name::text, '') ilike '%' || v_q || '%' or coalesce(i.area::text, '') ilike '%' || v_q || '%'
        or coalesce(i.address::text, '') ilike '%' || v_q || '%' or coalesce(i.technician::text, '') ilike '%' || v_q || '%'
        or (length(regexp_replace(v_q, '\D', '', 'g')) >= 3
            and regexp_replace(coalesce(i.phone::text, ''), '\D', '', 'g') like '%' || regexp_replace(v_q, '\D', '', 'g') || '%')
  )
  select json_build_object(
    'today', v_today, 'can_edit', v_lv >= 2,
    'total', (select count(*) from f),
    'today_count', (select count(*) from f where f.scheduled_date::text = v_today and f.status::text <> 'cancelled'),
    'counts', coalesce((select json_object_agg(c.st, c.n) from (select f.status::text as st, count(*) as n from f group by 1) c), '{}'::json),
    'technicians', coalesce((select json_agg(x.t order by x.t) from (
        select distinct btrim(i.technician::text) as t from public.sys_l_installations i where coalesce(btrim(i.technician::text), '') <> ''
        union select btrim(t.name::text) from public.sys_l_team_members t where coalesce(btrim(t.name::text), '') <> '') x), '[]'::json),
    'rows', coalesce((select json_agg(r.j order by r.sd nulls last, r.ca desc) from (
        select f.scheduled_date::text as sd, f.created_at as ca,
               to_jsonb(f) || jsonb_build_object('id', f.id::text,
                 'items', (select count(*) from public.sys_l_installation_items l where l.installation_id::text = f.id::text),
                 'photos', (select count(*) from public.sys_l_installation_photos p where p.installation_id::text = f.id::text)) as j
          from f
         where v_st is null or (v_st = 'today' and f.scheduled_date::text = v_today and f.status::text <> 'cancelled') or f.status::text = v_st
         order by f.scheduled_date nulls last, f.created_at desc
         limit 500) r), '[]'::json)
  ) into v_out;
  return v_out;
end;
$$;
revoke execute on function public.sys_inst_list(text, text) from public, anon;
grant execute on function public.sys_inst_list(text, text) to authenticated;

-- one installation + its parts + photos (+ the old stock list for the parts picker, and names for the technician box)
create or replace function public.sys_inst_get(p_id text)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv int := public.sys_lvl('tuya-suez', 'installs');
  v_i  jsonb;
begin
  if v_lv = 0 then raise exception 'not allowed'; end if;
  select to_jsonb(i) || jsonb_build_object('id', i.id::text) into v_i from public.sys_l_installations i where i.id::text = p_id;
  if v_i is null then raise exception 'installation not found'; end if;
  return json_build_object(
    'installation', v_i,
    'can_edit', v_lv >= 2,
    'is_admin', v_lv = 9,
    'items', coalesce((select json_agg(json_build_object('id', l.id::text, 'item_id', l.item_id::text, 'qty', l.qty,
                 'created_at', l.created_at, 'name', s.name, 'unit', s.unit) order by l.created_at)
               from public.sys_l_installation_items l left join public.sys_l_inventory_items s on s.id::text = l.item_id::text
              where l.installation_id::text = p_id), '[]'::json),
    'photos', coalesce((select json_agg(json_build_object('id', p.id::text, 'kind', p.kind, 'path', p.path,
                 'uploaded_by', p.uploaded_by, 'created_at', p.created_at) order by p.created_at)
               from public.sys_l_installation_photos p where p.installation_id::text = p_id), '[]'::json),
    'stock', case when v_lv >= 2 then coalesce((select json_agg(json_build_object('id', s.id::text, 'name', s.name,
                 'unit', s.unit, 'quantity', s.quantity) order by s.name) from public.sys_l_inventory_items s), '[]'::json) else '[]'::json end,
    'technicians', coalesce((select json_agg(x.t order by x.t) from (
                 select distinct btrim(i.technician::text) as t from public.sys_l_installations i where coalesce(btrim(i.technician::text), '') <> ''
                 union select btrim(t.name::text) from public.sys_l_team_members t where coalesce(btrim(t.name::text), '') <> '') x), '[]'::json)
  );
end;
$$;
revoke execute on function public.sys_inst_get(text) from public, anon;
grant execute on function public.sys_inst_get(text) to authenticated;

-- add (p_id null) or edit an installation. p_data keys: customer_name, phone, area, address, technician,
-- scheduled_date, scheduled_time, status (pending|in_progress|done|cancelled), notes. Only the keys sent are changed.
create or replace function public.sys_inst_save(p_id text, p_data jsonb)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_lv   int := public.sys_lvl('tuya-suez', 'installs');
  v_me   text := public.sys_my_email();
  v_d    jsonb;
  r      public.sys_l_installations%rowtype;
  v_old  jsonb;
  v_id   public.sys_l_installations.id%type;
  v_idt  text;
  v_name text;
  v_tech text;
  v_st   text;
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  select jsonb_object_agg(k, case when jsonb_typeof(v) = 'string' and btrim(v #>> '{}') = '' then 'null'::jsonb
                                  when jsonb_typeof(v) = 'string' then to_jsonb(btrim(v #>> '{}')) else v end)
    into v_d from jsonb_each(coalesce(p_data, '{}'::jsonb)) as e(k, v)
   where k in ('customer_name','phone','area','address','technician','scheduled_date','scheduled_time','status','notes');
  v_d := coalesce(v_d, '{}'::jsonb);
  if v_d ? 'status' and (v_d ->> 'status') is not null and (v_d ->> 'status') not in ('pending','in_progress','done','cancelled') then
    raise exception 'bad status';
  end if;
  r := jsonb_populate_record(null::public.sys_l_installations, v_d);

  if p_id is null or p_id = '' then
    if coalesce(btrim(r.customer_name::text), '') = '' then raise exception 'name required'; end if;
    insert into public.sys_l_installations (customer_name, phone, area, address, technician, scheduled_date, scheduled_time, status, notes, created_by, updated_at)
    values (r.customer_name, r.phone, r.area, r.address, r.technician, r.scheduled_date, r.scheduled_time,
            coalesce(r.status, 'pending'), r.notes, v_me, now())
    returning id into v_id;
    v_idt := v_id::text; v_name := r.customer_name::text; v_tech := r.technician::text; v_st := coalesce(r.status::text, 'pending');
    perform public.sys_log('inst.create', 'tuya-suez', v_idt, jsonb_build_object('summary', 'تركيب جديد «' || v_name || '»'));
  else
    select to_jsonb(i) into v_old from public.sys_l_installations i where i.id::text = p_id for update;
    if v_old is null then raise exception 'installation not found'; end if;
    if v_d ? 'customer_name' and coalesce(btrim(r.customer_name::text), '') = '' then raise exception 'name required'; end if;
    update public.sys_l_installations i set
      customer_name  = case when v_d ? 'customer_name' then r.customer_name else i.customer_name end,
      phone          = case when v_d ? 'phone' then r.phone else i.phone end,
      area           = case when v_d ? 'area' then r.area else i.area end,
      address        = case when v_d ? 'address' then r.address else i.address end,
      technician     = case when v_d ? 'technician' then r.technician else i.technician end,
      scheduled_date = case when v_d ? 'scheduled_date' then r.scheduled_date else i.scheduled_date end,
      scheduled_time = case when v_d ? 'scheduled_time' then r.scheduled_time else i.scheduled_time end,
      status         = case when v_d ? 'status' then coalesce(r.status, i.status) else i.status end,
      notes          = case when v_d ? 'notes' then r.notes else i.notes end,
      updated_at     = now()
     where i.id::text = p_id;
    v_idt := p_id;
    select i.customer_name::text, i.technician::text, i.status::text into v_name, v_tech, v_st from public.sys_l_installations i where i.id::text = p_id;
    perform public.sys_log('inst.update', 'tuya-suez', v_idt, jsonb_build_object(
      'summary', 'تعديل تركيب «' || coalesce(v_name, '') || '»'
                 || case when v_st is distinct from (v_old ->> 'status') then ' — الحالة: ' ||
                      case v_st when 'pending' then 'مستني' when 'in_progress' then 'شغالين فيها' when 'done' then 'خلصت' else 'اتلغت' end else '' end,
      'before', v_old, 'changes', v_d));
  end if;

  -- tell the technician (when the name is one person in team_members with an email) and, when done, the installs managers
  if coalesce(v_tech, '') <> '' and (v_old is null or v_tech is distinct from (v_old ->> 'technician')) then
    perform public.sys_notify('tuya-suez', array[public.sys_crm_owner_email(v_tech)], v_me, 'inst.assign', 'تركيب عليك — Tuya Suez',
      '«' || coalesce(v_name, '') || '»' || coalesce(' — ' || (select i.scheduled_date::text from public.sys_l_installations i where i.id::text = v_idt), ''),
      jsonb_build_object('route', 'install/' || v_idt));
  end if;
  if v_st = 'done' and (v_old is null or (v_old ->> 'status') is distinct from 'done') then
    perform public.sys_notify('tuya-suez', public.sys_recipients('tuya-suez', 'installs', 'approve'), v_me, 'inst.done', 'تركيب خلص — Tuya Suez',
      public.sys_name_of(v_me) || ' قفل تركيب «' || coalesce(v_name, '') || '»', jsonb_build_object('route', 'install/' || v_idt));
  end if;
  return v_idt;
end;
$$;
revoke execute on function public.sys_inst_save(text, jsonb) from public, anon;
grant execute on function public.sys_inst_save(text, jsonb) to authenticated;

-- parts: the stock logic stays in the old CRM's own functions (install_take_item / install_return_item), called as-is
create or replace function public.sys_inst_item_take(p_inst text, p_item text, p_qty numeric)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_name text;
  v_item text;
begin
  if public.sys_lvl('tuya-suez', 'installs') < 2 then raise exception 'not allowed'; end if;
  if p_qty is null or p_qty <= 0 then raise exception 'qty must be more than zero'; end if;
  select i.customer_name::text into v_name from public.sys_l_installations i where i.id::text = p_inst;
  if not found then raise exception 'installation not found'; end if;
  select s.name::text into v_item from public.sys_l_inventory_items s where s.id::text = p_item;
  if not found then raise exception 'item not found'; end if;
  begin
    execute format('select public.install_take_item(p_installation => %L, p_item => %L, p_qty => %L)', p_inst, p_item, p_qty::text);
  exception when others then
    if sqlerrm ilike '%not enough%' then raise exception 'not enough stock'; end if;
    raise exception 'old stock function refused: %', sqlerrm;
  end;
  perform public.sys_log('inst.item.take', 'tuya-suez', p_inst, jsonb_build_object(
    'summary', 'خرج ' || trim_scale(p_qty)::text || ' «' || coalesce(v_item, '') || '» لتركيب «' || coalesce(v_name, '') || '»', 'item', p_item, 'qty', p_qty));
end;
$$;
revoke execute on function public.sys_inst_item_take(text, text, numeric) from public, anon;
grant execute on function public.sys_inst_item_take(text, text, numeric) to authenticated;

create or replace function public.sys_inst_item_return(p_inst text, p_line text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_l record;
begin
  if public.sys_lvl('tuya-suez', 'installs') < 2 then raise exception 'not allowed'; end if;
  select l.qty::numeric as qty, s.name::text as name, i.customer_name::text as cust into v_l
    from public.sys_l_installation_items l
    join public.sys_l_installations i on i.id::text = l.installation_id::text
    left join public.sys_l_inventory_items s on s.id::text = l.item_id::text
   where l.id::text = p_line and l.installation_id::text = p_inst;
  if not found then raise exception 'line not found'; end if;
  begin
    execute format('select public.install_return_item(p_line => %L)', p_line);
  exception when others then
    raise exception 'old stock function refused: %', sqlerrm;
  end;
  perform public.sys_log('inst.item.return', 'tuya-suez', p_inst, jsonb_build_object(
    'summary', 'رجع ' || trim_scale(v_l.qty)::text || ' «' || coalesce(v_l.name, '') || '» من تركيب «' || coalesce(v_l.cust, '') || '» للمخزن', 'line', p_line));
end;
$$;
revoke execute on function public.sys_inst_item_return(text, text) from public, anon;
grant execute on function public.sys_inst_item_return(text, text) to authenticated;

-- photos: the file goes to the storage bucket «install-photos» from the page (same as the old CRM); the row is written here
create or replace function public.sys_inst_photo_add(p_inst text, p_kind text, p_path text)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_id   text;
  v_name text;
begin
  if public.sys_lvl('tuya-suez', 'installs') < 2 then raise exception 'not allowed'; end if;
  if p_kind is null or p_kind not in ('before','after') then raise exception 'bad kind'; end if;
  if coalesce(p_path, '') = '' or position(p_inst || '/' in p_path) <> 1 or p_path like '%..%' then raise exception 'bad path'; end if;
  insert into public.sys_l_installation_photos (installation_id, kind, path, uploaded_by)
  select i.id, p_kind, p_path, public.sys_my_email() from public.sys_l_installations i where i.id::text = p_inst
  returning id::text into v_id;
  if v_id is null then raise exception 'installation not found'; end if;
  select i.customer_name::text into v_name from public.sys_l_installations i where i.id::text = p_inst;
  perform public.sys_log('inst.photo.add', 'tuya-suez', p_inst, jsonb_build_object(
    'summary', 'صورة ' || case p_kind when 'before' then 'قبل' else 'بعد' end || ' لتركيب «' || coalesce(v_name, '') || '»', 'path', p_path));
  return v_id;
end;
$$;
revoke execute on function public.sys_inst_photo_add(text, text, text) from public, anon;
grant execute on function public.sys_inst_photo_add(text, text, text) to authenticated;

-- only the person who uploaded the photo, or an admin. Returns the storage path (the page removes the file).
create or replace function public.sys_inst_photo_delete(p_id text)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_p record;
begin
  if public.sys_lvl('tuya-suez', 'installs') < 2 then raise exception 'not allowed'; end if;
  select p.path::text as path, p.kind::text as kind, p.installation_id::text as inst, lower(coalesce(p.uploaded_by::text, '')) as by_email
    into v_p from public.sys_l_installation_photos p where p.id::text = p_id;
  if not found then raise exception 'photo not found'; end if;
  if not (public.sys_is_admin() or v_p.by_email = public.sys_my_email()) then raise exception 'not allowed'; end if;
  perform public.sys_log('inst.photo.delete', 'tuya-suez', v_p.inst, jsonb_build_object('summary', 'مسح صورة تركيب', 'path', v_p.path, 'kind', v_p.kind, 'uploaded_by', v_p.by_email));
  delete from public.sys_l_installation_photos p where p.id::text = p_id;
  return v_p.path;
end;
$$;
revoke execute on function public.sys_inst_photo_delete(text) from public, anon;
grant execute on function public.sys_inst_photo_delete(text) to authenticated;

-- =====================================================================================
-- 3) المنتجات وأسعارها — الأدمن بس (public.sys_l_products, nothing altered)
-- =====================================================================================
create or replace function public.sys_products_admin()
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return coalesce((select json_agg(json_build_object('id', p.id::text, 'code', p.code, 'name', p.name, 'description', p.description,
           'category', p.category, 'brand', p.brand, 'end_user_price', p.end_user_price, 'dealer_price', p.dealer_price,
           'image_url', p.image_url, 'active', coalesce(p.active, true)) order by p.category, p.name)
      from public.sys_l_products p), '[]'::json);
end;
$$;
revoke execute on function public.sys_products_admin() from public, anon;
grant execute on function public.sys_products_admin() to authenticated;

-- add (p_id null) or edit a product. p_data keys: code, name, description, category, brand, end_user_price, dealer_price,
-- active, image_url. Only the keys sent are changed; the row before the change is kept in sys_audit.
create or replace function public.sys_product_save(p_id text, p_data jsonb)
returns text language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_d   jsonb;
  r     public.sys_l_products%rowtype;
  v_old jsonb;
  v_id  text;
  v_sum text;
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  select jsonb_object_agg(k, case when jsonb_typeof(v) = 'string' and btrim(v #>> '{}') = '' then 'null'::jsonb
                                  when jsonb_typeof(v) = 'string' then to_jsonb(btrim(v #>> '{}')) else v end)
    into v_d from jsonb_each(coalesce(p_data, '{}'::jsonb)) as e(k, v)
   where k in ('code','name','description','category','brand','end_user_price','dealer_price','active','image_url');
  v_d := coalesce(v_d, '{}'::jsonb);
  r := jsonb_populate_record(null::public.sys_l_products, v_d);
  if r.end_user_price < 0 or r.dealer_price < 0 then raise exception 'price must be zero or more'; end if;

  if p_id is null or p_id = '' then
    if coalesce(btrim(r.name::text), '') = '' then raise exception 'name required'; end if;
    insert into public.sys_l_products (code, name, description, category, brand, end_user_price, dealer_price, active, image_url)
    values (r.code, r.name, r.description, coalesce(r.category, 'Other'), r.brand, r.end_user_price, r.dealer_price, coalesce(r.active, true), r.image_url)
    returning id::text into v_id;
    perform public.sys_log('crm.product.create', 'tuya-suez', v_id, jsonb_build_object(
      'summary', 'منتج جديد «' || r.name || '»' || coalesce(' — ' || trim_scale(r.end_user_price::numeric)::text || ' ج', ''), 'data', v_d));
    return v_id;
  end if;

  select to_jsonb(p) into v_old from public.sys_l_products p where p.id::text = p_id for update;
  if v_old is null then raise exception 'product not found'; end if;
  if v_d ? 'name' and coalesce(btrim(r.name::text), '') = '' then raise exception 'name required'; end if;
  update public.sys_l_products p set
    code           = case when v_d ? 'code' then r.code else p.code end,
    name           = case when v_d ? 'name' then r.name else p.name end,
    description    = case when v_d ? 'description' then r.description else p.description end,
    category       = case when v_d ? 'category' then coalesce(r.category, p.category) else p.category end,
    brand          = case when v_d ? 'brand' then r.brand else p.brand end,
    end_user_price = case when v_d ? 'end_user_price' then r.end_user_price else p.end_user_price end,
    dealer_price   = case when v_d ? 'dealer_price' then r.dealer_price else p.dealer_price end,
    active         = case when v_d ? 'active' then coalesce(r.active, p.active) else p.active end,
    image_url      = case when v_d ? 'image_url' then r.image_url else p.image_url end
   where p.id::text = p_id;
  v_sum := 'تعديل منتج «' || coalesce(r.name::text, v_old ->> 'name') || '»'
    || case when v_d ? 'end_user_price' and (v_old ->> 'end_user_price')::numeric is distinct from r.end_user_price::numeric
            then ' — سعر العميل: ' || coalesce(trim_scale((v_old ->> 'end_user_price')::numeric)::text, '—') || ' ← ' || coalesce(trim_scale(r.end_user_price::numeric)::text, '—') else '' end
    || case when v_d ? 'dealer_price' and (v_old ->> 'dealer_price')::numeric is distinct from r.dealer_price::numeric
            then ' — سعر الديلر: ' || coalesce(trim_scale((v_old ->> 'dealer_price')::numeric)::text, '—') || ' ← ' || coalesce(trim_scale(r.dealer_price::numeric)::text, '—') else '' end
    || case when v_d ? 'active' and r.active is not null and (v_old ->> 'active')::boolean is distinct from r.active
            then case when r.active then ' — اتفعّل' else ' — اتوقّف' end else '' end;
  perform public.sys_log('crm.product.update', 'tuya-suez', p_id, jsonb_build_object('summary', v_sum, 'before', v_old, 'changes', v_d));
  return p_id;
end;
$$;
revoke execute on function public.sys_product_save(text, jsonb) from public, anon;
grant execute on function public.sys_product_save(text, jsonb) to authenticated;

-- =====================================================================================
-- 4) المشتريات
-- =====================================================================================
-- what the purchase form needs: suppliers, stock items, warehouses
create or replace function public.sys_purchase_refs(p_company text)
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if public.sys_lvl(p_company, 'purchasing') = 0 then raise exception 'not allowed'; end if;
  return json_build_object(
    'suppliers', coalesce((select json_agg(json_build_object('id', s.id, 'name', s.name, 'phone', s.phone) order by s.name)
                   from public.sys_suppliers s where s.company = p_company and s.active), '[]'::json),
    'items', coalesce((select json_agg(json_build_object('id', i.id, 'code', i.code, 'name', i.name, 'unit', i.unit,
                   'qty', (select coalesce(sum(st.qty), 0) from public.sys_stock st where st.item_id = i.id),
                   'last_price', (select l.unit_price from public.sys_purchase_lines l join public.sys_purchases p on p.id = l.purchase_id
                                   where l.item_id = i.id and p.status <> 'cancelled' order by p.purchase_date desc, p.created_at desc limit 1))
                   order by i.name) from public.sys_items i where i.company = p_company and i.active), '[]'::json),
    'warehouses', coalesce((select json_agg(json_build_object('id', w.id, 'name', w.name) order by w.name)
                   from public.sys_warehouses w where w.company = p_company and w.active), '[]'::json));
end;
$$;
revoke execute on function public.sys_purchase_refs(text) from public, anon;
grant execute on function public.sys_purchase_refs(text) to authenticated;

create or replace function public.sys_supplier_save(p_company text, p_id uuid, p_name text, p_phone text default null, p_notes text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id   uuid;
  v_name text := btrim(coalesce(p_name, ''));
begin
  if public.sys_lvl(p_company, 'purchasing') < 2 then raise exception 'not allowed'; end if;
  if v_name = '' then raise exception 'name required'; end if;
  if exists (select 1 from public.sys_suppliers s where s.company = p_company and lower(btrim(s.name)) = lower(v_name) and s.id is distinct from p_id) then
    raise exception 'supplier exists';
  end if;
  if p_id is null then
    insert into public.sys_suppliers (company, name, phone, notes, created_by)
    values (p_company, v_name, nullif(btrim(coalesce(p_phone, '')), ''), nullif(btrim(coalesce(p_notes, '')), ''), public.sys_my_email())
    returning id into v_id;
  else
    update public.sys_suppliers set name = v_name, phone = nullif(btrim(coalesce(p_phone, '')), ''), notes = nullif(btrim(coalesce(p_notes, '')), '')
     where id = p_id and company = p_company returning id into v_id;
    if v_id is null then raise exception 'supplier not found'; end if;
  end if;
  perform public.sys_log('supplier.save', p_company, v_id::text,
    jsonb_build_object('summary', case when p_id is null then 'مورد جديد «' else 'تعديل مورد «' end || v_name || '»', 'phone', p_phone));
  return v_id;
end;
$$;
revoke execute on function public.sys_supplier_save(text, uuid, text, text, text) from public, anon;
grant execute on function public.sys_supplier_save(text, uuid, text, text, text) to authenticated;

create or replace function public.sys_suppliers_list(p_company text)
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if public.sys_lvl(p_company, 'purchasing') = 0 then raise exception 'not allowed'; end if;
  return coalesce((select json_agg(json_build_object('id', s.id, 'name', s.name, 'phone', s.phone, 'notes', s.notes,
      'purchases', (select count(*) from public.sys_purchases p where p.supplier_id = s.id and p.status <> 'cancelled'),
      'total', (select coalesce(sum(p.total), 0) from public.sys_purchases p where p.supplier_id = s.id and p.status <> 'cancelled'),
      'due', (select coalesce(sum(p.total - p.paid), 0) from public.sys_purchases p where p.supplier_id = s.id and p.status <> 'cancelled'))
      order by s.name) from public.sys_suppliers s where s.company = p_company and s.active), '[]'::json);
end;
$$;
revoke execute on function public.sys_suppliers_list(text) from public, anon;
grant execute on function public.sys_suppliers_list(text) to authenticated;

-- p_filter: null/'' = everything not cancelled | 'due' (لسه عليه فلوس) | 'not_received' | 'cancelled'
create or replace function public.sys_purchases_list(p_company text, p_q text default null, p_filter text default null)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_q   text := nullif(btrim(coalesce(p_q, '')), '');
  v_f   text := coalesce(nullif(btrim(coalesce(p_filter, '')), ''), 'all');
  v_out json;
begin
  if public.sys_lvl(p_company, 'purchasing') = 0 then raise exception 'not allowed'; end if;
  with f as (
    select p.*, s.name as supplier_name
      from public.sys_purchases p join public.sys_suppliers s on s.id = p.supplier_id
     where p.company = p_company
       and (v_q is null or p.number ilike '%' || v_q || '%' or s.name ilike '%' || v_q || '%' or coalesce(p.invoice_ref, '') ilike '%' || v_q || '%')
  ), live as (select * from f where f.status <> 'cancelled')
  select json_build_object(
    'can_edit', public.sys_lvl(p_company, 'purchasing') >= 2,
    'totals', json_build_object(
      'count', (select count(*) from live), 'total', (select coalesce(sum(total), 0) from live),
      'paid', (select coalesce(sum(paid), 0) from live), 'due', (select coalesce(sum(total - paid), 0) from live),
      'not_received', (select count(*) from live where received_at is null)),
    'rows', coalesce((select json_agg(json_build_object('id', f.id, 'number', f.number, 'supplier_name', f.supplier_name,
               'purchase_date', f.purchase_date, 'total', f.total, 'paid', f.paid, 'due', f.total - f.paid, 'status', f.status,
               'received', f.received_at is not null,
               'lines', (select count(*) from public.sys_purchase_lines l where l.purchase_id = f.id))
               order by f.purchase_date desc, f.created_at desc)
             from f where case v_f when 'cancelled' then f.status = 'cancelled'
                                   when 'due' then f.status <> 'cancelled' and f.total > f.paid
                                   when 'not_received' then f.status <> 'cancelled' and f.received_at is null
                                   else f.status <> 'cancelled' end), '[]'::json)
  ) into v_out;
  return v_out;
end;
$$;
revoke execute on function public.sys_purchases_list(text, text, text) from public, anon;
grant execute on function public.sys_purchases_list(text, text, text) to authenticated;

create or replace function public.sys_purchase_get(p_id uuid)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_p  public.sys_purchases;
  v_lv int;
begin
  select * into v_p from public.sys_purchases p where p.id = p_id;
  if not found then raise exception 'purchase not found'; end if;
  v_lv := public.sys_lvl(v_p.company, 'purchasing');
  if v_lv = 0 then raise exception 'not allowed'; end if;
  return json_build_object(
    'purchase', to_jsonb(v_p) || jsonb_build_object(
      'supplier_name', (select s.name from public.sys_suppliers s where s.id = v_p.supplier_id),
      'supplier_phone', (select s.phone from public.sys_suppliers s where s.id = v_p.supplier_id),
      'warehouse_name', (select w.name from public.sys_warehouses w where w.id = v_p.warehouse_id),
      'due', v_p.total - v_p.paid, 'received', v_p.received_at is not null,
      'created_by_name', public.sys_name_of(v_p.created_by), 'received_by_name', public.sys_name_of(v_p.received_by)),
    'lines', coalesce((select json_agg(json_build_object('item_id', l.item_id, 'name', l.name, 'unit', i.unit, 'qty', l.qty,
               'unit_price', l.unit_price, 'line_total', l.line_total) order by l.sort_order)
               from public.sys_purchase_lines l join public.sys_items i on i.id = l.item_id where l.purchase_id = p_id), '[]'::json),
    'payments', coalesce((select json_agg(json_build_object('at', a.at, 'by', public.sys_name_of(a.actor), 'amount', a.details -> 'amount',
               'note', a.details ->> 'note') order by a.at)
               from public.sys_audit a where a.action = 'purchase.pay' and a.target = p_id::text), '[]'::json),
    'can_edit', v_lv >= 2 and v_p.status = 'open',
    'can_edit_lines', v_lv >= 2 and v_p.status = 'open' and v_p.received_at is null,
    'can_cancel', v_p.status = 'open' and v_p.received_at is null and v_p.paid = 0
                  and (v_lv >= 3 or (v_lv >= 2 and v_p.created_by = public.sys_my_email())));
end;
$$;
revoke execute on function public.sys_purchase_get(uuid) from public, anon;
grant execute on function public.sys_purchase_get(uuid) to authenticated;

-- add (p_id null) or edit a purchase. Totals are worked out here.
-- p_head: supplier_id | supplier_name (a new supplier is created by name), purchase_date, invoice_ref, shipping, notes,
--         paid (only when adding: what was paid on the spot)
-- p_lines: [{item_id | name (+unit): a new stock item is created by name, qty, unit_price}]
-- After «اتستلم» the lines are locked (the stock already moved); notes / invoice_ref / shipping can still be edited.
create or replace function public.sys_purchase_save(p_id uuid, p_company text, p_head jsonb, p_lines jsonb)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_h     jsonb := coalesce(p_head, '{}'::jsonb);
  v_old   public.sys_purchases;
  v_co    text := p_company;
  v_sup   uuid;
  v_sname text;
  v_ship  numeric;
  v_paid  numeric;
  v_sub   numeric := 0;
  v_total numeric;
  v_id    uuid;
  v_num   text;
  v_lines jsonb := '[]'::jsonb;
  it      jsonb;
  v_item  uuid;
  v_iname text;
  v_qty   numeric;
  v_price numeric;
  n       int := 0;
  v_locked boolean := false;
begin
  if p_id is not null then
    select * into v_old from public.sys_purchases p where p.id = p_id for update;
    if not found then raise exception 'purchase not found'; end if;
    v_co := v_old.company;
    if v_old.status <> 'open' then raise exception 'purchase is cancelled'; end if;
    v_locked := v_old.received_at is not null;
  end if;
  if public.sys_lvl(v_co, 'purchasing') < 2 then raise exception 'not allowed'; end if;

  -- supplier
  v_sup := nullif(v_h ->> 'supplier_id', '')::uuid;
  if v_sup is not null then
    select s.name into v_sname from public.sys_suppliers s where s.id = v_sup and s.company = v_co;
    if v_sname is null then raise exception 'supplier not found'; end if;
  else
    v_sname := btrim(coalesce(v_h ->> 'supplier_name', ''));
    if v_sname = '' then
      if p_id is null then raise exception 'supplier required'; end if;
      v_sup := v_old.supplier_id;
      select s.name into v_sname from public.sys_suppliers s where s.id = v_sup;
    else
      select s.id into v_sup from public.sys_suppliers s where s.company = v_co and lower(btrim(s.name)) = lower(v_sname);
      if v_sup is null then
        insert into public.sys_suppliers (company, name, phone, created_by)
        values (v_co, v_sname, nullif(btrim(coalesce(v_h ->> 'supplier_phone', '')), ''), v_me) returning id into v_sup;
        perform public.sys_log('supplier.save', v_co, v_sup::text, jsonb_build_object('summary', 'مورد جديد «' || v_sname || '»'));
      end if;
    end if;
  end if;

  -- lines
  if v_locked then
    select coalesce(sum(l.line_total), 0) into v_sub from public.sys_purchase_lines l where l.purchase_id = p_id;
  else
    if jsonb_typeof(coalesce(p_lines, 'null'::jsonb)) <> 'array' then raise exception 'add at least one line'; end if;
    for it in select value from jsonb_array_elements(p_lines) loop
      v_item := nullif(it ->> 'item_id', '')::uuid;
      v_iname := btrim(coalesce(it ->> 'name', ''));
      if v_item is null and v_iname = '' then continue; end if;
      v_qty := nullif(it ->> 'qty', '')::numeric;
      if v_qty is null or v_qty <= 0 then raise exception 'qty must be more than zero'; end if;
      v_price := coalesce(nullif(it ->> 'unit_price', '')::numeric, 0);
      if v_price < 0 then raise exception 'price must be zero or more'; end if;
      if v_item is not null then
        select i.name into v_iname from public.sys_items i where i.id = v_item and i.company = v_co and i.active;
        if v_iname is null then raise exception 'item not found in this company'; end if;
      else
        select i.id, i.name into v_item, v_iname from public.sys_items i
         where i.company = v_co and i.active and lower(btrim(i.name)) = lower(v_iname) order by i.created_at limit 1;
        if v_item is null then
          v_iname := btrim(it ->> 'name');
          insert into public.sys_items (company, name, unit)
          values (v_co, v_iname, coalesce(nullif(btrim(coalesce(it ->> 'unit', '')), ''), 'قطعة')) returning id into v_item;
          perform public.sys_log('item.save', v_co, v_item::text, jsonb_build_object('name', v_iname, 'created', true, 'from', 'purchase'));
        end if;
      end if;
      v_sub := v_sub + round(v_qty * v_price, 2);
      v_lines := v_lines || jsonb_build_array(jsonb_build_object('item_id', v_item, 'name', v_iname, 'qty', v_qty,
        'unit_price', v_price, 'line_total', round(v_qty * v_price, 2), 'sort_order', n));
      n := n + 1;
    end loop;
    if n = 0 then raise exception 'add at least one line'; end if;
  end if;

  v_ship := coalesce(nullif(v_h ->> 'shipping', '')::numeric, case when p_id is null then 0 else v_old.shipping end);
  if v_ship < 0 then raise exception 'shipping must be zero or more'; end if;
  v_total := v_sub + v_ship;
  v_paid := case when p_id is null then coalesce(nullif(v_h ->> 'paid', '')::numeric, 0) else v_old.paid end;
  if v_paid < 0 or v_paid > v_total then raise exception 'paid is more than total'; end if;

  if p_id is null then
    v_num := 'PO-' || to_char(nextval('public.sys_purchase_no_seq'), 'FM0000');
    insert into public.sys_purchases (company, number, supplier_id, purchase_date, invoice_ref, subtotal, shipping, total, paid, notes, created_by)
    values (v_co, v_num, v_sup, coalesce(nullif(v_h ->> 'purchase_date', '')::date, (now() at time zone 'Africa/Cairo')::date),
            nullif(btrim(coalesce(v_h ->> 'invoice_ref', '')), ''), v_sub, v_ship, v_total, v_paid,
            nullif(btrim(coalesce(v_h ->> 'notes', '')), ''), v_me)
    returning id into v_id;
    if v_paid > 0 then
      perform public.sys_log('purchase.pay', v_co, v_id::text, jsonb_build_object(
        'summary', 'دفعة ' || trim_scale(v_paid)::text || ' ج لـ «' || v_sname || '» على ' || v_num, 'amount', v_paid, 'note', 'عند الشراء'));
    end if;
  else
    v_id := p_id; v_num := v_old.number;
    update public.sys_purchases p set
      supplier_id   = case when v_locked then p.supplier_id else v_sup end,
      purchase_date = coalesce(nullif(v_h ->> 'purchase_date', '')::date, p.purchase_date),
      invoice_ref   = case when v_h ? 'invoice_ref' then nullif(btrim(coalesce(v_h ->> 'invoice_ref', '')), '') else p.invoice_ref end,
      notes         = case when v_h ? 'notes' then nullif(btrim(coalesce(v_h ->> 'notes', '')), '') else p.notes end,
      subtotal = v_sub, shipping = v_ship, total = v_total, updated_at = now()
     where p.id = p_id;
    if not v_locked then delete from public.sys_purchase_lines l where l.purchase_id = p_id; end if;
  end if;
  if not v_locked then
    insert into public.sys_purchase_lines (purchase_id, item_id, name, qty, unit_price, line_total, sort_order)
    select v_id, x.item_id, x.name, x.qty, x.unit_price, x.line_total, x.sort_order
      from jsonb_to_recordset(v_lines) as x(item_id uuid, name text, qty numeric, unit_price numeric, line_total numeric, sort_order int);
  end if;
  perform public.sys_log(case when p_id is null then 'purchase.create' else 'purchase.update' end, v_co, v_id::text, jsonb_build_object(
    'summary', case when p_id is null then 'شراء جديد ' else 'تعديل شراء ' end || v_num || ' من «' || v_sname || '» — ' || trim_scale(v_total)::text || ' ج',
    'total', v_total, 'before', case when p_id is null then null else to_jsonb(v_old) end));
  return json_build_object('id', v_id, 'number', v_num, 'subtotal', v_sub, 'shipping', v_ship, 'total', v_total, 'paid', v_paid);
end;
$$;
revoke execute on function public.sys_purchase_save(uuid, text, jsonb, jsonb) from public, anon;
grant execute on function public.sys_purchase_save(uuid, text, jsonb, jsonb) to authenticated;

-- «اتدفع كام»: adds p_amount to what was paid (negative = correction). Never below 0 or above the total.
create or replace function public.sys_purchase_pay(p_id uuid, p_amount numeric, p_note text default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_p   public.sys_purchases;
  v_new numeric;
begin
  select * into v_p from public.sys_purchases p where p.id = p_id for update;
  if not found then raise exception 'purchase not found'; end if;
  if public.sys_lvl(v_p.company, 'purchasing') < 2 then raise exception 'not allowed'; end if;
  if v_p.status <> 'open' then raise exception 'purchase is cancelled'; end if;
  if p_amount is null or p_amount = 0 then raise exception 'amount required'; end if;
  v_new := v_p.paid + p_amount;
  if v_new < 0 or v_new > v_p.total then raise exception 'paid is more than total'; end if;
  update public.sys_purchases set paid = v_new, updated_at = now() where id = p_id;
  perform public.sys_log('purchase.pay', v_p.company, p_id::text, jsonb_build_object(
    'summary', case when p_amount > 0 then 'دفعة ' else 'تصحيح دفعة ' end || trim_scale(p_amount)::text || ' ج لـ «'
               || coalesce((select s.name from public.sys_suppliers s where s.id = v_p.supplier_id), '') || '» على ' || v_p.number
               || ' (الباقي ' || trim_scale(v_p.total - v_new)::text || ')',
    'amount', p_amount, 'note', nullif(btrim(coalesce(p_note, '')), '')));
  return json_build_object('paid', v_new, 'due', v_p.total - v_new);
end;
$$;
revoke execute on function public.sys_purchase_pay(uuid, numeric, text) from public, anon;
grant execute on function public.sys_purchase_pay(uuid, numeric, text) to authenticated;

-- «اتستلم»: every line goes into the warehouse (sys_stock + one 'in' move per item, ref purchase:<number>). Once only.
-- p_warehouse null: the company's only warehouse; with no warehouse at all «المخزن الرئيسي» is created.
create or replace function public.sys_purchase_receive(p_id uuid, p_warehouse uuid default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_p      public.sys_purchases;
  v_me     text := public.sys_my_email();
  v_wh     uuid := p_warehouse;
  v_whname text;
  v_sname  text;
  r        record;
  v_before numeric;
  v_n      int := 0;
begin
  select * into v_p from public.sys_purchases p where p.id = p_id for update;
  if not found then raise exception 'purchase not found'; end if;
  if public.sys_lvl(v_p.company, 'purchasing') < 2 then raise exception 'not allowed'; end if;
  if v_p.status <> 'open' then raise exception 'purchase is cancelled'; end if;
  if v_p.received_at is not null then raise exception 'already received'; end if;
  if v_wh is null then
    if (select count(*) from public.sys_warehouses w where w.company = v_p.company and w.active) > 1 then raise exception 'choose a warehouse'; end if;
    select w.id into v_wh from public.sys_warehouses w where w.company = v_p.company and w.active;
    if v_wh is null then
      insert into public.sys_warehouses (company, name) values (v_p.company, 'المخزن الرئيسي')
      on conflict (company, name) do update set active = true returning id into v_wh;
      perform public.sys_log('warehouse.save', v_p.company, v_wh::text, jsonb_build_object('name', 'المخزن الرئيسي', 'created', true));
    end if;
  end if;
  select w.name into v_whname from public.sys_warehouses w where w.id = v_wh and w.company = v_p.company and w.active;
  if v_whname is null then raise exception 'warehouse not found in this company'; end if;
  select s.name into v_sname from public.sys_suppliers s where s.id = v_p.supplier_id;

  for r in select l.item_id, sum(l.qty) as qty from public.sys_purchase_lines l where l.purchase_id = p_id group by l.item_id order by l.item_id loop
    insert into public.sys_stock (item_id, warehouse_id, qty) values (r.item_id, v_wh, 0) on conflict do nothing;
    select s.qty into v_before from public.sys_stock s where s.item_id = r.item_id and s.warehouse_id = v_wh for update;
    update public.sys_stock set qty = v_before + r.qty where item_id = r.item_id and warehouse_id = v_wh;
    insert into public.sys_moves (company, item_id, warehouse_id, kind, qty, qty_before, qty_after, ref, note, by_email)
    values (v_p.company, r.item_id, v_wh, 'in', r.qty, v_before, v_before + r.qty, 'purchase:' || v_p.number, 'شراء من ' || coalesce(v_sname, ''), v_me);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'add at least one line'; end if;
  update public.sys_purchases set received_at = now(), received_by = v_me, warehouse_id = v_wh, updated_at = now() where id = p_id;
  perform public.sys_log('purchase.receive', v_p.company, p_id::text, jsonb_build_object(
    'summary', 'استلام ' || v_p.number || ' من «' || coalesce(v_sname, '') || '» — ' || v_n || ' صنف دخلوا «' || v_whname || '»',
    'warehouse', v_wh, 'items', v_n));
  perform public.sys_notify(v_p.company, public.sys_recipients(v_p.company, 'inventory', 'view'), v_me, 'purchase.receive',
    'وارد مخزن (شراء) — ' || public.sys_company_label(v_p.company),
    public.sys_name_of(v_me) || ' استلم ' || v_p.number || ' من «' || coalesce(v_sname, '') || '»: ' || v_n || ' صنف دخلوا «' || v_whname || '»',
    jsonb_build_object('route', 'purchase/' || p_id::text));
  return json_build_object('received', true, 'warehouse_id', v_wh, 'warehouse_name', v_whname, 'items', v_n);
end;
$$;
revoke execute on function public.sys_purchase_receive(uuid, uuid) from public, anon;
grant execute on function public.sys_purchase_receive(uuid, uuid) to authenticated;

-- cancel: only before receiving and with nothing paid (purchasing=approve / admin, or the person who entered it)
create or replace function public.sys_purchase_cancel(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_p  public.sys_purchases;
  v_lv int;
begin
  select * into v_p from public.sys_purchases p where p.id = p_id for update;
  if not found then raise exception 'purchase not found'; end if;
  v_lv := public.sys_lvl(v_p.company, 'purchasing');
  if not (v_lv >= 3 or (v_lv >= 2 and v_p.created_by = public.sys_my_email())) then raise exception 'not allowed'; end if;
  if v_p.status <> 'open' then raise exception 'purchase is cancelled'; end if;
  if v_p.received_at is not null then raise exception 'already received'; end if;
  if v_p.paid <> 0 then raise exception 'purchase has payments'; end if;
  if length(btrim(coalesce(p_reason, ''))) = 0 then raise exception 'reason required'; end if;
  update public.sys_purchases set status = 'cancelled', cancel_reason = btrim(p_reason), updated_at = now() where id = p_id;
  perform public.sys_log('purchase.cancel', v_p.company, p_id::text, jsonb_build_object('summary', 'إلغاء شراء ' || v_p.number || ' — ' || btrim(p_reason)));
end;
$$;
revoke execute on function public.sys_purchase_cancel(uuid, text) from public, anon;
grant execute on function public.sys_purchase_cancel(uuid, text) to authenticated;

-- =====================================================================================
-- 5) البيعة والتحصيل (شركة tuya-suez — على عروض الأسعار القديمة)
-- =====================================================================================
-- can I see this sale? admin / sales=approve: all. Others: I made it, or it is on one of my clients.
create or replace function public.sys_sale_can_see(p_created_by text, p_lead text)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare v_lv int := public.sys_crm_level();
begin
  if v_lv = 0 then return false; end if;
  if v_lv >= 3 then return true; end if;
  if lower(coalesce(p_created_by, '')) = public.sys_my_email() then return true; end if;
  return coalesce((select public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text) from public.sys_l_leads l where l.id::text = p_lead), false);
end;
$$;
revoke execute on function public.sys_sale_can_see(text, text) from public, anon, authenticated;

-- accepted quotations (that I can see) with no sale yet — the list behind «+ بيعة»
create or replace function public.sys_sale_candidates()
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv int := public.sys_crm_level();
  v_me text := public.sys_my_email();
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  return coalesce((select json_agg(json_build_object('id', q.id::text, 'quote_number', q.quote_number, 'quote_date', q.quote_date,
             'client_name', coalesce(l.name::text, q.client_name::text), 'total', q.total) order by q.created_at desc)
      from public.sys_l_quotations q left join public.sys_l_leads l on l.id::text = q.lead_id::text
     where q.status::text = 'accepted'
       and not exists (select 1 from public.sys_sales_orders o where o.quotation_id = q.id::text)
       and (v_lv >= 3 or lower(coalesce(q.created_by::text, '')) = v_me
            or (l.id is not null and public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text)))), '[]'::json);
end;
$$;
revoke execute on function public.sys_sale_candidates() from public, anon;
grant execute on function public.sys_sale_candidates() to authenticated;

-- the sale of a quotation (for the button on the quotation screen); null when there is none
create or replace function public.sys_sale_of_quote(p_quote text)
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if public.sys_crm_level() = 0 then raise exception 'not allowed'; end if;
  return (select json_build_object('id', o.id, 'number', o.number, 'status', o.status, 'total', o.total, 'paid', o.paid)
            from public.sys_sales_orders o
           where o.quotation_id = p_quote and public.sys_sale_can_see(o.created_by, o.lead_id));
end;
$$;
revoke execute on function public.sys_sale_of_quote(text) from public, anon;
grant execute on function public.sys_sale_of_quote(text) to authenticated;

-- «حوّل لبيعة»: only an accepted quotation, one sale per quotation (a second call returns the same sale).
-- The total is the quotation's total. The client becomes «اتقفل ✓» (won).
create or replace function public.sys_sale_from_quote(p_quote text, p_notes text default null)
returns json language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_lv   int := public.sys_crm_level();
  v_me   text := public.sys_my_email();
  v_q    jsonb;
  v_l    record;
  v_o    public.sys_sales_orders;
  v_id   uuid;
  v_num  text;
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  select to_jsonb(q) into v_q from public.sys_l_quotations q where q.id::text = p_quote for update;
  if v_q is null then raise exception 'quotation not found'; end if;
  select l.id::text as id, l.name::text as name, l.phone::text as phone, l.status::text as status,
         public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text) as ok
    into v_l from public.sys_l_leads l where l.id::text = v_q ->> 'lead_id';
  if not (v_lv >= 3 or lower(coalesce(v_q ->> 'created_by', '')) = v_me or coalesce(v_l.ok, false)) then raise exception 'not allowed'; end if;
  select * into v_o from public.sys_sales_orders o where o.quotation_id = p_quote;
  if found then return json_build_object('id', v_o.id, 'number', v_o.number, 'created', false); end if;
  if v_q ->> 'status' is distinct from 'accepted' then raise exception 'quotation is not accepted'; end if;
  if v_l.id is null then raise exception 'a quotation needs a client'; end if;

  v_num := 'SO-' || to_char(nextval('public.sys_sale_no_seq'), 'FM0000');
  insert into public.sys_sales_orders (company, number, quotation_id, quote_number, lead_id, client_name, client_phone, items, total, notes, created_by)
  values ('tuya-suez', v_num, p_quote, v_q ->> 'quote_number', v_l.id, coalesce(v_l.name, v_q ->> 'client_name'), v_l.phone,
          coalesce((select jsonb_agg(jsonb_build_object('name', i.name, 'room', i.room, 'qty', i.qty, 'unit_price', i.unit_price,
                      'discount_pct', i.discount_pct) order by i.sort_order) from public.sys_l_quotation_items i where i.quotation_id::text = p_quote), '[]'::jsonb),
          coalesce((v_q ->> 'total')::numeric, 0), nullif(btrim(coalesce(p_notes, '')), ''), v_me)
  returning id into v_id;
  if v_l.status is distinct from 'won' then
    update public.sys_l_leads l set status = 'won' where l.id::text = v_l.id;
  end if;
  perform public.sys_log('sale.create', 'tuya-suez', v_id::text, jsonb_build_object(
    'summary', 'بيعة ' || v_num || ' لـ «' || coalesce(v_l.name, '') || '» من العرض ' || coalesce(v_q ->> 'quote_number', '') || ' — '
               || trim_scale(coalesce((v_q ->> 'total')::numeric, 0))::text || ' ج',
    'quotation', p_quote, 'lead', v_l.id, 'lead_status_before', v_l.status));
  perform public.sys_notify('tuya-suez', public.sys_recipients('tuya-suez', 'sales', 'approve'), v_me, 'sale.create', 'بيعة جديدة — Tuya Suez',
    public.sys_name_of(v_me) || ' سجّل بيعة ' || v_num || ' لـ «' || coalesce(v_l.name, '') || '» — ' || trim_scale(coalesce((v_q ->> 'total')::numeric, 0))::text || ' ج',
    jsonb_build_object('route', 'sale/' || v_id::text));
  return json_build_object('id', v_id, 'number', v_num, 'created', true);
end;
$$;
revoke execute on function public.sys_sale_from_quote(text, text) from public, anon;
grant execute on function public.sys_sale_from_quote(text, text) to authenticated;

-- p_filter: null/'' = everything not cancelled | 'due' (لسه عليه تحصيل) | 'paid' | 'cancelled'
create or replace function public.sys_sales_list(p_q text default null, p_filter text default null)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_q   text := nullif(btrim(coalesce(p_q, '')), '');
  v_f   text := coalesce(nullif(btrim(coalesce(p_filter, '')), ''), 'all');
  v_out json;
begin
  if public.sys_crm_level() = 0 then raise exception 'not allowed'; end if;
  with f as (
    select o.* from public.sys_sales_orders o
     where public.sys_sale_can_see(o.created_by, o.lead_id)
       and (v_q is null or o.number ilike '%' || v_q || '%' or coalesce(o.client_name, '') ilike '%' || v_q || '%'
            or coalesce(o.quote_number, '') ilike '%' || v_q || '%'
            or (length(regexp_replace(v_q, '\D', '', 'g')) >= 3
                and regexp_replace(coalesce(o.client_phone, ''), '\D', '', 'g') like '%' || regexp_replace(v_q, '\D', '', 'g') || '%'))
  ), live as (select * from f where f.status <> 'cancelled')
  select json_build_object(
    'totals', json_build_object('count', (select count(*) from live), 'total', (select coalesce(sum(total), 0) from live),
                                'paid', (select coalesce(sum(paid), 0) from live), 'due', (select coalesce(sum(total - paid), 0) from live)),
    'rows', coalesce((select json_agg(json_build_object('id', f.id, 'number', f.number, 'quote_number', f.quote_number,
               'client_name', f.client_name, 'total', f.total, 'paid', f.paid, 'due', f.total - f.paid, 'status', f.status,
               'created_at', f.created_at, 'created_by_name', public.sys_name_of(f.created_by)) order by f.created_at desc)
             from f where case v_f when 'cancelled' then f.status = 'cancelled'
                                   when 'due' then f.status = 'open' and f.total > f.paid
                                   when 'paid' then f.status = 'paid'
                                   else f.status <> 'cancelled' end), '[]'::json)
  ) into v_out;
  return v_out;
end;
$$;
revoke execute on function public.sys_sales_list(text, text) from public, anon;
grant execute on function public.sys_sales_list(text, text) to authenticated;

create or replace function public.sys_sale_get(p_id uuid)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_o    public.sys_sales_orders;
  v_lv   int := public.sys_crm_level();
  v_inst json := '[]'::json;
begin
  select * into v_o from public.sys_sales_orders o where o.id = p_id;
  if not found then raise exception 'sale not found'; end if;
  if not public.sys_sale_can_see(v_o.created_by, v_o.lead_id) then raise exception 'not allowed'; end if;
  if public.sys_crm_digits(v_o.client_phone) <> '' then
    select coalesce(json_agg(json_build_object('id', s.id::text, 'customer_name', s.customer_name, 'technician', s.technician,
             'scheduled_date', s.scheduled_date, 'status', s.status) order by s.scheduled_date desc nulls last), '[]'::json) into v_inst
      from public.sys_l_installations s where public.sys_crm_digits(s.phone::text) = public.sys_crm_digits(v_o.client_phone);
  end if;
  return json_build_object(
    'order', to_jsonb(v_o) || jsonb_build_object('due', v_o.total - v_o.paid, 'created_by_name', public.sys_name_of(v_o.created_by)),
    'payments', coalesce((select json_agg(json_build_object('id', p.id, 'amount', p.amount, 'method', p.method, 'paid_on', p.paid_on,
                  'note', p.note, 'by_name', public.sys_name_of(p.by_email), 'created_at', p.created_at) order by p.created_at)
                  from public.sys_sales_payments p where p.order_id = p_id), '[]'::json),
    'installations', v_inst,
    'can_pay', v_lv >= 2 and v_o.status = 'open',
    'can_fix', v_lv = 9 and v_o.status <> 'cancelled',
    'can_cancel', v_lv = 9 and v_o.status <> 'cancelled',
    'can_install', public.sys_lvl('tuya-suez', 'installs') >= 2);
end;
$$;
revoke execute on function public.sys_sale_get(uuid) from public, anon;
grant execute on function public.sys_sale_get(uuid) to authenticated;

-- «التحصيل»: one payment. Never more than what is left. A negative amount is a correction (admin only).
create or replace function public.sys_sale_pay(p_id uuid, p_amount numeric, p_method text default 'cash', p_date date default null, p_note text default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_o   public.sys_sales_orders;
  v_lv  int := public.sys_crm_level();
  v_me  text := public.sys_my_email();
  v_new numeric;
  v_st  text;
  v_m   text := coalesce(nullif(btrim(coalesce(p_method, '')), ''), 'cash');
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  select * into v_o from public.sys_sales_orders o where o.id = p_id for update;
  if not found then raise exception 'sale not found'; end if;
  if not public.sys_sale_can_see(v_o.created_by, v_o.lead_id) then raise exception 'not allowed'; end if;
  if v_o.status = 'cancelled' then raise exception 'sale is cancelled'; end if;
  if p_amount is null or p_amount = 0 then raise exception 'amount required'; end if;
  if p_amount < 0 and v_lv < 9 then raise exception 'not allowed'; end if;
  if v_m not in ('cash','transfer','instapay','wallet','cheque','other') then raise exception 'bad method'; end if;
  v_new := v_o.paid + p_amount;
  if v_new > v_o.total then raise exception 'more than what is left: %', trim_scale(v_o.total - v_o.paid); end if;
  if v_new < 0 then raise exception 'paid is more than total'; end if;
  v_st := case when v_new >= v_o.total and v_o.total > 0 then 'paid' else 'open' end;
  insert into public.sys_sales_payments (order_id, amount, method, paid_on, note, by_email)
  values (p_id, p_amount, v_m, coalesce(p_date, (now() at time zone 'Africa/Cairo')::date), nullif(btrim(coalesce(p_note, '')), ''), v_me);
  update public.sys_sales_orders set paid = v_new, status = v_st, updated_at = now() where id = p_id;
  perform public.sys_log('sale.pay', 'tuya-suez', p_id::text, jsonb_build_object(
    'summary', case when p_amount > 0 then 'تحصيل ' else 'تصحيح تحصيل ' end || trim_scale(p_amount)::text || ' ج من «' || coalesce(v_o.client_name, '')
               || '» على ' || v_o.number || ' (الباقي ' || trim_scale(v_o.total - v_new)::text || ')', 'amount', p_amount, 'method', v_m));
  perform public.sys_notify('tuya-suez', public.sys_recipients('tuya-suez', 'sales', 'approve') || array[lower(coalesce(v_o.created_by, ''))], v_me, 'sale.pay',
    case when v_st = 'paid' then 'بيعة اتحصّلت بالكامل — Tuya Suez' else 'تحصيل — Tuya Suez' end,
    public.sys_name_of(v_me) || ' حصّل ' || trim_scale(p_amount)::text || ' ج من «' || coalesce(v_o.client_name, '') || '» (' || v_o.number
      || ') — الباقي ' || trim_scale(v_o.total - v_new)::text, jsonb_build_object('route', 'sale/' || p_id::text));
  return json_build_object('paid', v_new, 'due', v_o.total - v_new, 'status', v_st);
end;
$$;
revoke execute on function public.sys_sale_pay(uuid, numeric, text, date, text) from public, anon;
grant execute on function public.sys_sale_pay(uuid, numeric, text, date, text) to authenticated;

-- admin only. The payments stay recorded (nothing is deleted); the quotation and the client are not touched.
create or replace function public.sys_sale_cancel(p_id uuid, p_reason text)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_o public.sys_sales_orders;
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  select * into v_o from public.sys_sales_orders o where o.id = p_id for update;
  if not found then raise exception 'sale not found'; end if;
  if v_o.status = 'cancelled' then raise exception 'sale is cancelled'; end if;
  if length(btrim(coalesce(p_reason, ''))) = 0 then raise exception 'reason required'; end if;
  update public.sys_sales_orders set status = 'cancelled', cancel_reason = btrim(p_reason), updated_at = now() where id = p_id;
  perform public.sys_log('sale.cancel', 'tuya-suez', p_id::text, jsonb_build_object(
    'summary', 'إلغاء بيعة ' || v_o.number || ' («' || coalesce(v_o.client_name, '') || '») — ' || btrim(p_reason), 'paid', v_o.paid));
end;
$$;
revoke execute on function public.sys_sale_cancel(uuid, text) from public, anon;
grant execute on function public.sys_sale_cancel(uuid, text) to authenticated;

-- =====================================================================================
-- 6) the two shared functions that must know the new actions
-- =====================================================================================
-- same as 115, except: a purchase receive sends ONE notification (from sys_purchase_receive), not one per item
create or replace function public.sys_trg_move()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_item   record;
  v_wh     text;
  v_rec    text[];
  v_total  numeric;
  v_delta  numeric;
  v_label  text := public.sys_company_label(new.company);
begin
  if new.ref = 'legacy-import' or new.ref like 'purchase:%' then return new; end if;
  if new.kind not in ('in','out','adjust') then return new; end if;
  select i.name, i.unit, i.min_qty into v_item from public.sys_items i where i.id = new.item_id;
  select w.name into v_wh from public.sys_warehouses w where w.id = new.warehouse_id;
  v_rec := public.sys_recipients(new.company, 'inventory', 'view');

  if new.kind in ('in','out') then
    perform public.sys_notify(new.company, v_rec, new.by_email, 'stock.' || new.kind,
      case new.kind when 'in' then 'وارد مخزن — ' else 'صادر مخزن — ' end || v_label,
      public.sys_name_of(new.by_email) || (case new.kind when 'in' then ' سجّل وارد ' else ' سجّل صادر ' end)
        || trim_scale(new.qty)::text || ' ' || coalesce(v_item.unit, '')
        || ' من «' || coalesce(v_item.name, '') || '» — ' || coalesce(v_wh, '')
        || ' (الرصيد ' || trim_scale(new.qty_after)::text || ')',
      jsonb_build_object('move', new.id, 'item', new.item_id, 'warehouse', new.warehouse_id, 'qty', new.qty));
  end if;

  if v_item.min_qty is not null then
    select coalesce(sum(s.qty), 0) into v_total from public.sys_stock s where s.item_id = new.item_id;
    v_delta := case new.kind when 'in' then new.qty when 'out' then -new.qty else new.qty end;
    if v_total <= v_item.min_qty and (v_total - v_delta) > v_item.min_qty then
      perform public.sys_notify(new.company, v_rec, null, 'stock.low',
        'نقص مخزون — ' || v_label,
        '«' || coalesce(v_item.name, '') || '» نزل لـ ' || trim_scale(v_total)::text
          || ' ' || coalesce(v_item.unit, '') || ' (الحد الأدنى ' || trim_scale(v_item.min_qty)::text || ')',
        jsonb_build_object('item', new.item_id, 'total', v_total, 'min_qty', v_item.min_qty));
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.sys_trg_move() from public, anon, authenticated;

-- «مين عمل إيه»: same as 117 + purchases, sales, installations, products
create or replace function public.sys_activity_list(p_limit int default 100)
returns table (at timestamptz, actor text, company text, module text, action text, summary text)
language plpgsql stable security definer set search_path = '' as $$
#variable_conflict use_column
declare
  v_me    text := public.sys_my_email();
  v_admin boolean;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  return query
    with base as (
      select a.id, a.at, a.actor, a.company, a.action, a.target, a.details,
             case when a.action in ('admin.set','permission.set','permission.template') then 'users'
                  when a.action like 'task.%' then 'tasks'
                  when a.action like 'crm.%' or a.action like 'sale.%' then 'sales'
                  when a.action like 'purchase.%' or a.action like 'supplier.%' then 'purchasing'
                  when a.action like 'inst.%' then 'installs'
                  else 'inventory' end as module
        from public.sys_audit a
       where a.action <> 'crm.quote.lines_replaced'
    ), vis as (
      select b.* from base b
       where v_admin
          or (b.module = 'inventory' and b.company is not null and public.sys_can(b.company, 'inventory', 'view'))
          or (b.module = 'tasks' and b.company is not null and public.sys_can(b.company, 'tasks', 'approve'))
          or (b.module = 'purchasing' and b.company is not null and public.sys_can(b.company, 'purchasing', 'view'))
          or (b.module = 'installs' and public.sys_can('tuya-suez', 'installs', 'view'))
          or (b.module = 'sales' and b.actor = v_me)
          or (b.module = 'users' and b.target = v_me)
       order by b.at desc, b.id desc
       limit greatest(1, least(coalesce(p_limit, 100), 1000))
    )
    select v.at, v.actor, v.company, v.module, v.action,
           case
             when v.action = 'admin.set' then v.target || case when (v.details ->> 'on')::boolean then ' بقى مدير' else ' اتشال من المديرين' end
             when v.action = 'permission.set' then v.target || ': ' || coalesce(v.details ->> 'module', '')
                  || case when v.details ->> 'level' is null then ' — اتشالت الصلاحية' else ' — ' || (v.details ->> 'level') end
             when v.action = 'permission.template' then v.target || ': قالب «' ||
                  case v.details ->> 'template' when 'sales' then 'مبيعات' when 'tech' then 'فني' when 'ops' then 'مدير تشغيل' else coalesce(v.details ->> 'template', '') end || '»'
             when v.action = 'stock.in'  then 'وارد ' || (v.details ->> 'qty') || ' من «' || coalesce(it.name, '؟') || '»'
             when v.action = 'stock.out' then 'صادر ' || (v.details ->> 'qty') || ' من «' || coalesce(it.name, '؟') || '»'
             when v.action = 'stock.transfer' then 'تحويل ' || (v.details ->> 'qty') || ' من «' || coalesce(it.name, '؟') || '»'
             when v.action = 'item.save' then case when (v.details ->> 'created')::boolean then 'صنف جديد «' else 'تعديل صنف «' end || coalesce(v.details ->> 'name', '') || '»'
             when v.action = 'warehouse.save' then case when (v.details ->> 'created')::boolean then 'مخزن جديد «' else 'تعديل مخزن «' end || coalesce(v.details ->> 'name', '') || '»'
             when v.action = 'count.start' then 'فتح جرد'
             when v.action = 'count.post' then 'رحّل جرد (' || coalesce(v.details ->> 'adjusted', '0') || ' تسوية من ' || coalesce(v.details ->> 'lines', '0') || ' سطر)'
             when v.action = 'legacy.import' then 'استيراد المخزون القديم (' || coalesce(v.details ->> 'imported', '0') || ' صنف)'
             when v.action like 'task.%' then coalesce(v.details ->> 'summary', v.action) || ' — «' || coalesce(v.details ->> 'title', '') || '»'
             else coalesce(v.details ->> 'summary', v.action)
           end
      from vis v
      left join public.sys_items it on it.id::text = v.target and v.action like 'stock.%'
     order by v.at desc, v.id desc;
end;
$$;
revoke execute on function public.sys_activity_list(int) from public, anon;
grant execute on function public.sys_activity_list(int) to authenticated;

-- =====================================================================================
-- 7) storage: extra policies (names sys_*) so system users can upload — the old policies are not touched.
--    If this block is refused (rights on storage.objects), the rest of the file still runs and a NOTICE says so.
-- =====================================================================================
do $$
begin
  if to_regclass('storage.objects') is null then
    raise notice 'sys 118: storage.objects not found — photo policies skipped';
    return;
  end if;
  begin
    drop policy if exists sys_install_photos_read on storage.objects;
    drop policy if exists sys_install_photos_add on storage.objects;
    drop policy if exists sys_install_photos_remove on storage.objects;
    drop policy if exists sys_product_images_read on storage.objects;
    drop policy if exists sys_product_images_add on storage.objects;
    drop policy if exists sys_product_images_change on storage.objects;
    create policy sys_install_photos_read on storage.objects for select to authenticated
      using (bucket_id = 'install-photos' and public.sys_can('tuya-suez', 'installs', 'view') and public.sys_l_is_installation((storage.foldername(name))[1]));
    create policy sys_install_photos_add on storage.objects for insert to authenticated
      with check (bucket_id = 'install-photos' and public.sys_can('tuya-suez', 'installs', 'edit') and public.sys_l_is_installation((storage.foldername(name))[1]));
    create policy sys_install_photos_remove on storage.objects for delete to authenticated
      using (bucket_id = 'install-photos' and public.sys_can('tuya-suez', 'installs', 'edit') and public.sys_l_is_installation((storage.foldername(name))[1]));
    create policy sys_product_images_read on storage.objects for select to authenticated
      using (bucket_id = 'ts-product-images' and public.sys_is_admin());
    create policy sys_product_images_add on storage.objects for insert to authenticated
      with check (bucket_id = 'ts-product-images' and public.sys_is_admin());
    create policy sys_product_images_change on storage.objects for update to authenticated
      using (bucket_id = 'ts-product-images' and public.sys_is_admin())
      with check (bucket_id = 'ts-product-images' and public.sys_is_admin());
  exception when others then
    raise notice 'sys 118: storage policies were not created (%) — photo upload will follow the old policies only', sqlerrm;
  end;
end $$;

-- #####################################################################################
-- ## from AIX migration 119_sys_dashboard.sql
-- #####################################################################################
-- =====================================================================================
-- 1) المخزن: باب واحد
-- =====================================================================================
-- the one place stock changes (same body as 114's sys_move, without the permission check: callers check their own)
create or replace function public.sys_stock_move(p_company text, p_item uuid, p_warehouse uuid, p_kind text, p_qty numeric,
                                                 p_ref text default null, p_note text default null, p_log boolean default true)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_before numeric;
  v_after  numeric;
  v_me     text := public.sys_my_email();
begin
  if p_kind is null or p_kind not in ('in','out') then raise exception 'kind must be in or out'; end if;
  if p_qty is null or p_qty <= 0 then raise exception 'qty must be > 0'; end if;
  if not exists (select 1 from public.sys_items i where i.id = p_item and i.company = p_company and i.active) then
    raise exception 'item not found in this company';
  end if;
  if not exists (select 1 from public.sys_warehouses w where w.id = p_warehouse and w.company = p_company and w.active) then
    raise exception 'warehouse not found in this company';
  end if;
  insert into public.sys_stock (item_id, warehouse_id, qty) values (p_item, p_warehouse, 0) on conflict do nothing;
  select s.qty into v_before from public.sys_stock s
   where s.item_id = p_item and s.warehouse_id = p_warehouse for update;
  v_after := case when p_kind = 'in' then v_before + p_qty else v_before - p_qty end;
  if v_after < 0 then raise exception 'insufficient stock: have %, need %', v_before, p_qty; end if;
  update public.sys_stock set qty = v_after where item_id = p_item and warehouse_id = p_warehouse;
  insert into public.sys_moves (company, item_id, warehouse_id, kind, qty, qty_before, qty_after, ref, note, by_email)
  values (p_company, p_item, p_warehouse, p_kind, p_qty, v_before, v_after, p_ref, p_note, v_me);
  if coalesce(p_log, true) then
    perform public.sys_log('stock.' || p_kind, p_company, p_item::text,
      jsonb_build_object('warehouse', p_warehouse, 'qty', p_qty, 'before', v_before, 'after', v_after, 'ref', p_ref));
  end if;
  return json_build_object('qty_before', v_before, 'qty_after', v_after);
end;
$$;
revoke execute on function public.sys_stock_move(text, uuid, uuid, text, numeric, text, text, boolean) from public, anon, authenticated;

-- manual in / out (inventory = edit): the permission check, then the same door
create or replace function public.sys_move(p_company text, p_item uuid, p_warehouse uuid, p_kind text, p_qty numeric,
                                           p_ref text default null, p_note text default null)
returns json language plpgsql security definer set search_path = '' as $$
begin
  if not public.sys_can(p_company, 'inventory', 'edit') then raise exception 'not allowed'; end if;
  return public.sys_stock_move(p_company, p_item, p_warehouse, p_kind, p_qty, p_ref, p_note, true);
end;
$$;
revoke execute on function public.sys_move(text, uuid, uuid, text, numeric, text, text) from public, anon;
grant execute on function public.sys_move(text, uuid, uuid, text, numeric, text, text) to authenticated;

-- which warehouse: the one given (checked), else the company's only one, else «المخزن الرئيسي»; none at all -> it is created
create or replace function public.sys_wh_pick(p_company text, p_warehouse uuid)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_wh uuid;
  v_n  int;
begin
  if p_warehouse is not null then
    select w.id into v_wh from public.sys_warehouses w where w.id = p_warehouse and w.company = p_company and w.active;
    if v_wh is null then raise exception 'warehouse not found in this company'; end if;
    return v_wh;
  end if;
  select count(*) into v_n from public.sys_warehouses w where w.company = p_company and w.active;
  if v_n = 1 then
    select w.id into v_wh from public.sys_warehouses w where w.company = p_company and w.active;
  elsif v_n > 1 then
    select w.id into v_wh from public.sys_warehouses w where w.company = p_company and w.active and w.name = 'المخزن الرئيسي';
    if v_wh is null then raise exception 'choose a warehouse'; end if;
  else
    insert into public.sys_warehouses (company, name) values (p_company, 'المخزن الرئيسي')
    on conflict (company, name) do update set active = true returning id into v_wh;
    perform public.sys_log('warehouse.save', p_company, v_wh::text, jsonb_build_object('name', 'المخزن الرئيسي', 'created', true));
  end if;
  return v_wh;
end;
$$;
revoke execute on function public.sys_wh_pick(text, uuid) from public, anon, authenticated;

-- same as 118, through the one door
create or replace function public.sys_purchase_receive(p_id uuid, p_warehouse uuid default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_p      public.sys_purchases;
  v_me     text := public.sys_my_email();
  v_wh     uuid;
  v_whname text;
  v_sname  text;
  r        record;
  v_n      int := 0;
begin
  select * into v_p from public.sys_purchases p where p.id = p_id for update;
  if not found then raise exception 'purchase not found'; end if;
  if public.sys_lvl(v_p.company, 'purchasing') < 2 then raise exception 'not allowed'; end if;
  if v_p.status <> 'open' then raise exception 'purchase is cancelled'; end if;
  if v_p.received_at is not null then raise exception 'already received'; end if;
  if p_warehouse is null and (select count(*) from public.sys_warehouses w where w.company = v_p.company and w.active) > 1 then
    raise exception 'choose a warehouse';
  end if;
  v_wh := public.sys_wh_pick(v_p.company, p_warehouse);
  select w.name into v_whname from public.sys_warehouses w where w.id = v_wh;
  select s.name into v_sname from public.sys_suppliers s where s.id = v_p.supplier_id;
  for r in select l.item_id, sum(l.qty) as qty from public.sys_purchase_lines l where l.purchase_id = p_id group by l.item_id order by l.item_id loop
    perform public.sys_stock_move(v_p.company, r.item_id, v_wh, 'in', r.qty, 'purchase:' || v_p.number, 'شراء من ' || coalesce(v_sname, ''), false);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'add at least one line'; end if;
  update public.sys_purchases set received_at = now(), received_by = v_me, warehouse_id = v_wh, updated_at = now() where id = p_id;
  perform public.sys_log('purchase.receive', v_p.company, p_id::text, jsonb_build_object(
    'summary', 'استلام ' || v_p.number || ' من «' || coalesce(v_sname, '') || '» — ' || v_n || ' صنف دخلوا «' || v_whname || '»',
    'warehouse', v_wh, 'items', v_n));
  perform public.sys_notify(v_p.company, public.sys_recipients(v_p.company, 'inventory', 'view'), v_me, 'purchase.receive',
    'وارد مخزن (شراء) — ' || public.sys_company_label(v_p.company),
    public.sys_name_of(v_me) || ' استلم ' || v_p.number || ' من «' || coalesce(v_sname, '') || '»: ' || v_n || ' صنف دخلوا «' || v_whname || '»',
    jsonb_build_object('route', 'purchase/' || p_id::text));
  return json_build_object('received', true, 'warehouse_id', v_wh, 'warehouse_name', v_whname, 'items', v_n);
end;
$$;
revoke execute on function public.sys_purchase_receive(uuid, uuid) from public, anon;
grant execute on function public.sys_purchase_receive(uuid, uuid) to authenticated;

-- same as 118, except: purchase / sale moves send ONE notification from their own function; the low-stock alert always runs
create or replace function public.sys_trg_move()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_item   record;
  v_wh     text;
  v_rec    text[];
  v_total  numeric;
  v_delta  numeric;
  v_label  text := public.sys_company_label(new.company);
  v_quiet  boolean := coalesce(new.ref like 'purchase:%' or new.ref like 'sale:%', false);
begin
  if new.ref = 'legacy-import' then return new; end if;   -- bulk import: no notification storm
  if new.kind not in ('in','out','adjust') then return new; end if;
  select i.name, i.unit, i.min_qty into v_item from public.sys_items i where i.id = new.item_id;
  select w.name into v_wh from public.sys_warehouses w where w.id = new.warehouse_id;
  v_rec := public.sys_recipients(new.company, 'inventory', 'view');

  if new.kind in ('in','out') and not v_quiet then
    perform public.sys_notify(new.company, v_rec, new.by_email, 'stock.' || new.kind,
      case new.kind when 'in' then 'وارد مخزن — ' else 'صادر مخزن — ' end || v_label,
      public.sys_name_of(new.by_email) || (case new.kind when 'in' then ' سجّل وارد ' else ' سجّل صادر ' end)
        || trim_scale(new.qty)::text || ' ' || coalesce(v_item.unit, '')
        || ' من «' || coalesce(v_item.name, '') || '» — ' || coalesce(v_wh, '')
        || coalesce(' — ' || nullif(new.note, ''), '')
        || ' (الرصيد ' || trim_scale(new.qty_after)::text || ')',
      jsonb_build_object('move', new.id, 'item', new.item_id, 'warehouse', new.warehouse_id, 'qty', new.qty));
  end if;

  if v_item.min_qty is not null then
    select coalesce(sum(s.qty), 0) into v_total from public.sys_stock s where s.item_id = new.item_id;
    v_delta := case new.kind when 'in' then new.qty when 'out' then -new.qty else new.qty end;
    if v_total <= v_item.min_qty and (v_total - v_delta) > v_item.min_qty then
      perform public.sys_notify(new.company, v_rec, null, 'stock.low',
        'نقص مخزون — ' || v_label,
        '«' || coalesce(v_item.name, '') || '» نزل لـ ' || trim_scale(v_total)::text
          || ' ' || coalesce(v_item.unit, '') || ' (الحد الأدنى ' || trim_scale(v_item.min_qty)::text || ')',
        jsonb_build_object('item', new.item_id, 'total', v_total, 'min_qty', v_item.min_qty));
    end if;
  end if;
  return new;
end;
$$;
revoke execute on function public.sys_trg_move() from public, anon, authenticated;

-- ---------- installations: parts from the system stock ----------
create table if not exists public.sys_inst_parts (
  id              uuid primary key default gen_random_uuid(),
  installation_id text not null,                       -- public.sys_l_installations.id (as text)
  item_id         uuid not null references public.sys_items(id),
  warehouse_id    uuid not null references public.sys_warehouses(id),
  qty             numeric not null check (qty > 0),
  taken_by        text,
  taken_at        timestamptz not null default now(),
  returned_by     text,
  returned_at     timestamptz                          -- null = still out on the job
);
create index if not exists sys_inst_parts_inst_idx on public.sys_inst_parts (installation_id);
alter table public.sys_inst_parts enable row level security;
revoke all on public.sys_inst_parts from anon, authenticated;

create or replace function public.sys_inst_part_take(p_inst text, p_item uuid, p_qty numeric, p_warehouse uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_name text;
  v_item text;
  v_wh   uuid;
  v_id   uuid;
begin
  if public.sys_lvl('tuya-suez', 'installs') < 2 then raise exception 'not allowed'; end if;
  select i.customer_name::text into v_name from public.sys_l_installations i where i.id::text = p_inst;
  if not found then raise exception 'installation not found'; end if;
  select i.name into v_item from public.sys_items i where i.id = p_item and i.company = 'tuya-suez';
  v_wh := public.sys_wh_pick('tuya-suez', p_warehouse);
  perform public.sys_stock_move('tuya-suez', p_item, v_wh, 'out', p_qty, 'install:' || p_inst, 'تركيب «' || coalesce(v_name, '') || '»', false);
  insert into public.sys_inst_parts (installation_id, item_id, warehouse_id, qty, taken_by)
  values (p_inst, p_item, v_wh, p_qty, public.sys_my_email()) returning id into v_id;
  perform public.sys_log('inst.item.take', 'tuya-suez', p_inst, jsonb_build_object(
    'summary', 'خرج ' || trim_scale(p_qty)::text || ' «' || coalesce(v_item, '') || '» لتركيب «' || coalesce(v_name, '') || '»', 'item', p_item, 'qty', p_qty, 'part', v_id));
  return v_id;
end;
$$;
revoke execute on function public.sys_inst_part_take(text, uuid, numeric, uuid) from public, anon;
grant execute on function public.sys_inst_part_take(text, uuid, numeric, uuid) to authenticated;

create or replace function public.sys_inst_part_return(p_part uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_p    public.sys_inst_parts;
  v_name text;
begin
  if public.sys_lvl('tuya-suez', 'installs') < 2 then raise exception 'not allowed'; end if;
  select * into v_p from public.sys_inst_parts p where p.id = p_part for update;
  if not found then raise exception 'line not found'; end if;
  if v_p.returned_at is not null then raise exception 'already returned'; end if;
  select i.customer_name::text into v_name from public.sys_l_installations i where i.id::text = v_p.installation_id;
  perform public.sys_stock_move('tuya-suez', v_p.item_id, v_p.warehouse_id, 'in', v_p.qty, 'install:' || v_p.installation_id,
    'مرتجع من تركيب «' || coalesce(v_name, '') || '»', false);
  update public.sys_inst_parts set returned_at = now(), returned_by = public.sys_my_email() where id = p_part;
  perform public.sys_log('inst.item.return', 'tuya-suez', v_p.installation_id, jsonb_build_object(
    'summary', 'رجع ' || trim_scale(v_p.qty)::text || ' «' || coalesce((select i.name from public.sys_items i where i.id = v_p.item_id), '')
               || '» من تركيب «' || coalesce(v_name, '') || '» للمخزن', 'part', p_part));
end;
$$;
revoke execute on function public.sys_inst_part_return(uuid) from public, anon;
grant execute on function public.sys_inst_part_return(uuid) to authenticated;

-- same as 118 + 'parts' (system stock, still out) and 'stock' is now the system stock of tuya-suez; 'items' = the old CRM lines
create or replace function public.sys_inst_get(p_id text)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv int := public.sys_lvl('tuya-suez', 'installs');
  v_i  jsonb;
begin
  if v_lv = 0 then raise exception 'not allowed'; end if;
  select to_jsonb(i) || jsonb_build_object('id', i.id::text) into v_i from public.sys_l_installations i where i.id::text = p_id;
  if v_i is null then raise exception 'installation not found'; end if;
  return json_build_object(
    'installation', v_i,
    'can_edit', v_lv >= 2,
    'is_admin', v_lv = 9,
    'parts', coalesce((select json_agg(json_build_object('id', p.id, 'item_id', p.item_id, 'qty', p.qty, 'created_at', p.taken_at,
                 'name', i.name, 'unit', i.unit, 'by_name', public.sys_name_of(p.taken_by)) order by p.taken_at)
               from public.sys_inst_parts p join public.sys_items i on i.id = p.item_id
              where p.installation_id = p_id and p.returned_at is null), '[]'::json),
    'items', coalesce((select json_agg(json_build_object('id', l.id::text, 'item_id', l.item_id::text, 'qty', l.qty,
                 'created_at', l.created_at, 'name', s.name, 'unit', s.unit) order by l.created_at)
               from public.sys_l_installation_items l left join public.sys_l_inventory_items s on s.id::text = l.item_id::text
              where l.installation_id::text = p_id), '[]'::json),
    'photos', coalesce((select json_agg(json_build_object('id', p.id::text, 'kind', p.kind, 'path', p.path,
                 'uploaded_by', p.uploaded_by, 'created_at', p.created_at) order by p.created_at)
               from public.sys_l_installation_photos p where p.installation_id::text = p_id), '[]'::json),
    'stock', case when v_lv >= 2 then coalesce((select json_agg(json_build_object('id', i.id, 'name', i.name, 'unit', i.unit, 'category', i.category,
                 'quantity', (select coalesce(sum(s.qty), 0) from public.sys_stock s where s.item_id = i.id)) order by i.name)
               from public.sys_items i where i.company = 'tuya-suez' and i.active), '[]'::json) else '[]'::json end,
    'technicians', coalesce((select json_agg(x.t order by x.t) from (
                 select distinct btrim(i.technician::text) as t from public.sys_l_installations i where coalesce(btrim(i.technician::text), '') <> ''
                 union select btrim(t.name::text) from public.sys_l_team_members t where coalesce(btrim(t.name::text), '') <> '') x), '[]'::json)
  );
end;
$$;
revoke execute on function public.sys_inst_get(text) from public, anon;
grant execute on function public.sys_inst_get(text) to authenticated;

-- ---------- sales: hand the goods over from the system stock ----------
create table if not exists public.sys_sale_deliveries (
  id           uuid primary key default gen_random_uuid(),
  order_id     uuid not null references public.sys_sales_orders(id),
  item_id      uuid not null references public.sys_items(id),
  warehouse_id uuid not null references public.sys_warehouses(id),
  qty          numeric not null check (qty > 0),
  by_email     text,
  created_at   timestamptz not null default now(),
  returned_by  text,
  returned_at  timestamptz
);
create index if not exists sys_sale_deliveries_order_idx on public.sys_sale_deliveries (order_id);
alter table public.sys_sale_deliveries enable row level security;
revoke all on public.sys_sale_deliveries from anon, authenticated;

-- p_lines: [{item_id, qty}] — all of them go out or none (one transaction). One notification for the whole hand-over.
create or replace function public.sys_sale_deliver(p_id uuid, p_lines jsonb, p_warehouse uuid default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_o  public.sys_sales_orders;
  v_me text := public.sys_my_email();
  v_wh uuid;
  r    record;
  v_n  int := 0;
  v_q  numeric := 0;
begin
  if public.sys_crm_level() < 2 then raise exception 'not allowed'; end if;
  select * into v_o from public.sys_sales_orders o where o.id = p_id for update;
  if not found then raise exception 'sale not found'; end if;
  if not public.sys_sale_can_see(v_o.created_by, v_o.lead_id) then raise exception 'not allowed'; end if;
  if v_o.status = 'cancelled' then raise exception 'sale is cancelled'; end if;
  if jsonb_typeof(coalesce(p_lines, 'null'::jsonb)) <> 'array' then raise exception 'add at least one line'; end if;
  v_wh := public.sys_wh_pick(v_o.company, p_warehouse);
  for r in select (x ->> 'item_id')::uuid as item_id, sum(nullif(x ->> 'qty', '')::numeric) as qty
             from jsonb_array_elements(p_lines) x where nullif(x ->> 'item_id', '') is not null group by 1 order by 1 loop
    if r.qty is null or r.qty <= 0 then raise exception 'qty must be more than zero'; end if;
    perform public.sys_stock_move(v_o.company, r.item_id, v_wh, 'out', r.qty, 'sale:' || v_o.number, 'بيعة «' || coalesce(v_o.client_name, '') || '»', false);
    insert into public.sys_sale_deliveries (order_id, item_id, warehouse_id, qty, by_email) values (p_id, r.item_id, v_wh, r.qty, v_me);
    v_n := v_n + 1; v_q := v_q + r.qty;
  end loop;
  if v_n = 0 then raise exception 'add at least one line'; end if;
  perform public.sys_log('sale.deliver', 'tuya-suez', p_id::text, jsonb_build_object(
    'summary', 'صرف ' || trim_scale(v_q)::text || ' قطعة (' || v_n || ' صنف) من المخزن على ' || v_o.number || ' («' || coalesce(v_o.client_name, '') || '»)', 'items', v_n, 'qty', v_q));
  perform public.sys_notify(v_o.company, public.sys_recipients(v_o.company, 'inventory', 'view'), v_me, 'sale.deliver',
    'صادر مخزن (بيعة) — ' || public.sys_company_label(v_o.company),
    public.sys_name_of(v_me) || ' صرف ' || trim_scale(v_q)::text || ' قطعة (' || v_n || ' صنف) على ' || v_o.number || ' — «' || coalesce(v_o.client_name, '') || '»',
    jsonb_build_object('route', 'sale/' || p_id::text));
  return json_build_object('items', v_n, 'qty', v_q);
end;
$$;
revoke execute on function public.sys_sale_deliver(uuid, jsonb, uuid) from public, anon;
grant execute on function public.sys_sale_deliver(uuid, jsonb, uuid) to authenticated;

create or replace function public.sys_sale_deliver_return(p_delivery uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_d public.sys_sale_deliveries;
  v_o public.sys_sales_orders;
begin
  if public.sys_crm_level() < 2 then raise exception 'not allowed'; end if;
  select * into v_d from public.sys_sale_deliveries d where d.id = p_delivery for update;
  if not found then raise exception 'line not found'; end if;
  if v_d.returned_at is not null then raise exception 'already returned'; end if;
  select * into v_o from public.sys_sales_orders o where o.id = v_d.order_id;
  if not public.sys_sale_can_see(v_o.created_by, v_o.lead_id) then raise exception 'not allowed'; end if;
  perform public.sys_stock_move(v_o.company, v_d.item_id, v_d.warehouse_id, 'in', v_d.qty, 'sale:' || v_o.number,
    'مرتجع من بيعة «' || coalesce(v_o.client_name, '') || '»', false);
  update public.sys_sale_deliveries set returned_at = now(), returned_by = public.sys_my_email() where id = p_delivery;
  perform public.sys_log('sale.deliver.return', 'tuya-suez', v_o.id::text, jsonb_build_object(
    'summary', 'رجع ' || trim_scale(v_d.qty)::text || ' «' || coalesce((select i.name from public.sys_items i where i.id = v_d.item_id), '')
               || '» من ' || v_o.number || ' للمخزن', 'delivery', p_delivery));
end;
$$;
revoke execute on function public.sys_sale_deliver_return(uuid) from public, anon;
grant execute on function public.sys_sale_deliver_return(uuid) to authenticated;

-- same as 118 + deliveries and the stock list for the hand-over sheet
create or replace function public.sys_sale_get(p_id uuid)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_o    public.sys_sales_orders;
  v_lv   int := public.sys_crm_level();
  v_inst json := '[]'::json;
begin
  select * into v_o from public.sys_sales_orders o where o.id = p_id;
  if not found then raise exception 'sale not found'; end if;
  if not public.sys_sale_can_see(v_o.created_by, v_o.lead_id) then raise exception 'not allowed'; end if;
  if public.sys_crm_digits(v_o.client_phone) <> '' then
    select coalesce(json_agg(json_build_object('id', s.id::text, 'customer_name', s.customer_name, 'technician', s.technician,
             'scheduled_date', s.scheduled_date, 'status', s.status) order by s.scheduled_date desc nulls last), '[]'::json) into v_inst
      from public.sys_l_installations s where public.sys_crm_digits(s.phone::text) = public.sys_crm_digits(v_o.client_phone);
  end if;
  return json_build_object(
    'order', to_jsonb(v_o) || jsonb_build_object('due', v_o.total - v_o.paid, 'created_by_name', public.sys_name_of(v_o.created_by)),
    'payments', coalesce((select json_agg(json_build_object('id', p.id, 'amount', p.amount, 'method', p.method, 'paid_on', p.paid_on,
                  'note', p.note, 'by_name', public.sys_name_of(p.by_email), 'created_at', p.created_at) order by p.created_at)
                  from public.sys_sales_payments p where p.order_id = p_id), '[]'::json),
    'deliveries', coalesce((select json_agg(json_build_object('id', d.id, 'item_id', d.item_id, 'name', i.name, 'unit', i.unit, 'qty', d.qty,
                  'by_name', public.sys_name_of(d.by_email), 'created_at', d.created_at) order by d.created_at)
                  from public.sys_sale_deliveries d join public.sys_items i on i.id = d.item_id
                 where d.order_id = p_id and d.returned_at is null), '[]'::json),
    'stock', case when v_lv >= 2 and v_o.status <> 'cancelled' then coalesce((select json_agg(json_build_object('id', i.id, 'name', i.name,
                  'unit', i.unit, 'category', i.category, 'product_id', i.product_id,
                  'quantity', (select coalesce(sum(s.qty), 0) from public.sys_stock s where s.item_id = i.id)) order by i.name)
                  from public.sys_items i where i.company = v_o.company and i.active), '[]'::json) else '[]'::json end,
    'installations', v_inst,
    'can_pay', v_lv >= 2 and v_o.status = 'open',
    'can_deliver', v_lv >= 2 and v_o.status <> 'cancelled',
    'can_fix', v_lv = 9 and v_o.status <> 'cancelled',
    'can_cancel', v_lv = 9 and v_o.status <> 'cancelled',
    'can_install', public.sys_lvl('tuya-suez', 'installs') >= 2);
end;
$$;
revoke execute on function public.sys_sale_get(uuid) from public, anon;
grant execute on function public.sys_sale_get(uuid) to authenticated;

-- =====================================================================================
-- 2) الفلوس — للمسموح لهم بس (sys_config.finance_viewers)، مش لكل أدمن
-- =====================================================================================
create table if not exists public.sys_balances (
  id         uuid primary key default gen_random_uuid(),
  account    text not null unique check (btrim(account) <> ''),   -- الحساب
  amount     numeric,                                             -- المتبقي (null = لسه ما اتكتبش)
  as_of      date,                                                -- بتاريخ إيه
  source     text,                                                -- المصدر (مثلاً: واتساب أيمن)
  updated_by text,                                                -- مين كتبه
  updated_at timestamptz,
  sort_order int not null default 0,
  created_at timestamptz not null default now()
);
create table if not exists public.sys_balance_log (
  id         bigint generated always as identity primary key,
  balance_id uuid not null references public.sys_balances(id),
  account    text not null,
  amount     numeric,
  as_of      date,
  source     text,
  by_email   text,
  at         timestamptz not null default now()
);
create index if not exists sys_balance_log_at_idx on public.sys_balance_log (at desc);
alter table public.sys_balances    enable row level security;
alter table public.sys_balance_log enable row level security;
revoke all on public.sys_balances, public.sys_balance_log from anon, authenticated;

-- the two starting accounts, with NO numbers (the CEO writes them)
insert into public.sys_balances (account, sort_order) values ('حسابات عبدالله', 1), ('حسابات Tuya Suez', 2) on conflict (account) do nothing;
-- who may see the money card. Ayman's email: مش موجود — Abdallah adds it from the card. A second Run never resets this list.
insert into public.sys_config (key, value) values ('finance_viewers', 'abdallahsad35@gmail.com') on conflict (key) do nothing;

create or replace function public.sys_finance_can()
returns boolean language sql stable security definer set search_path = '' as $$
  select public.sys_my_email() <> '' and exists (
    select 1 from public.sys_config c, unnest(string_to_array(c.value, ',')) as e
     where c.key = 'finance_viewers' and lower(btrim(e)) = public.sys_my_email());
$$;
revoke execute on function public.sys_finance_can() from public, anon, authenticated;

create or replace function public.sys_balances_get()
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_finance_can() then raise exception 'not allowed'; end if;
  return json_build_object(
    'accounts', coalesce((select json_agg(json_build_object('id', b.id, 'account', b.account, 'amount', b.amount, 'as_of', b.as_of,
                  'source', b.source, 'updated_by', b.updated_by, 'updated_by_name', case when b.updated_by is null then null else public.sys_name_of(b.updated_by) end,
                  'updated_at', b.updated_at) order by b.sort_order, b.created_at) from public.sys_balances b), '[]'::json),
    'total', (select sum(b.amount) from public.sys_balances b),
    'missing', (select count(*) from public.sys_balances b where b.amount is null),
    'last_updated', (select max(b.updated_at) from public.sys_balances b),
    'viewers', coalesce((select json_agg(json_build_object('email', lower(btrim(e)), 'name', public.sys_name_of(lower(btrim(e)))))
                  from public.sys_config c, unnest(string_to_array(c.value, ',')) as e where c.key = 'finance_viewers' and btrim(e) <> ''), '[]'::json),
    'history', coalesce((select json_agg(h.j) from (select json_build_object('account', l.account, 'amount', l.amount, 'as_of', l.as_of,
                  'source', l.source, 'by_name', public.sys_name_of(l.by_email), 'at', l.at) as j
                  from public.sys_balance_log l order by l.at desc, l.id desc limit 12) h), '[]'::json));
end;
$$;
revoke execute on function public.sys_balances_get() from public, anon;
grant execute on function public.sys_balances_get() to authenticated;

-- set what is left in an account (p_id) or add an account (p_id null + p_account). Every change is kept in sys_balance_log.
create or replace function public.sys_balance_save(p_id uuid, p_account text, p_amount numeric, p_as_of date default null, p_source text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_id   uuid;
  v_name text := nullif(btrim(coalesce(p_account, '')), '');
  v_me   text := public.sys_my_email();
  v_day  date := coalesce(p_as_of, (now() at time zone 'Africa/Cairo')::date);
  v_src  text := nullif(btrim(coalesce(p_source, '')), '');
begin
  if not public.sys_finance_can() then raise exception 'not allowed'; end if;
  if p_amount is null then raise exception 'amount required'; end if;
  if p_id is null then
    if v_name is null then raise exception 'name required'; end if;
    if exists (select 1 from public.sys_balances b where lower(btrim(b.account)) = lower(v_name)) then raise exception 'account exists'; end if;
    insert into public.sys_balances (account, amount, as_of, source, updated_by, updated_at, sort_order)
    values (v_name, p_amount, v_day, v_src, v_me, now(), (select coalesce(max(b.sort_order), 0) + 1 from public.sys_balances b))
    returning id into v_id;
  else
    update public.sys_balances b set account = coalesce(v_name, b.account), amount = p_amount, as_of = v_day, source = v_src,
           updated_by = v_me, updated_at = now()
     where b.id = p_id returning b.id, b.account into v_id, v_name;
    if v_id is null then raise exception 'account not found'; end if;
  end if;
  insert into public.sys_balance_log (balance_id, account, amount, as_of, source, by_email) values (v_id, v_name, p_amount, v_day, v_src, v_me);
  return v_id;
end;
$$;
revoke execute on function public.sys_balance_save(uuid, text, numeric, date, text) from public, anon;
grant execute on function public.sys_balance_save(uuid, text, numeric, date, text) to authenticated;

-- only someone already on the list can add / remove a viewer; nobody can take themselves off (the list can't end up empty)
create or replace function public.sys_finance_viewer_set(p_email text, p_on boolean)
returns text language plpgsql security definer set search_path = '' as $$
declare
  v_e    text := lower(btrim(coalesce(p_email, '')));
  v_list text[];
begin
  if not public.sys_finance_can() then raise exception 'not allowed'; end if;
  if v_e !~ '^[^@\s,]+@[^@\s,]+\.[^@\s,]+$' then raise exception 'bad email'; end if;
  if p_on is null then raise exception 'bad flag'; end if;
  select coalesce(array_agg(distinct lower(btrim(e))) filter (where btrim(e) <> ''), '{}') into v_list
    from public.sys_config c, unnest(string_to_array(c.value, ',')) as e where c.key = 'finance_viewers';
  if p_on then
    if not v_e = any(v_list) then v_list := v_list || v_e; end if;
  else
    if v_e = public.sys_my_email() then raise exception 'cannot remove yourself'; end if;
    v_list := array_remove(v_list, v_e);
  end if;
  update public.sys_config set value = array_to_string(v_list, ',') where key = 'finance_viewers';
  perform public.sys_log('finance.viewer', null, v_e, jsonb_build_object(
    'summary', v_e || case when p_on then ' بقى يشوف كارت الفلوس' else ' اتشال من كارت الفلوس' end, 'on', p_on));
  return array_to_string(v_list, ',');
end;
$$;
revoke execute on function public.sys_finance_viewer_set(text, boolean) from public, anon;
grant execute on function public.sys_finance_viewer_set(text, boolean) to authenticated;

-- =====================================================================================
-- 3) الداشبورد — كل قسم = null لو مالكش صلاحيته. مفيش أرقام فلوس الحسابات هنا (ليها دالتها)، بس علامة finance.
-- =====================================================================================
create or replace function public.sys_dashboard()
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_admin boolean;
  v_sales int;
  v_inst  int;
  v_today text := to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD');
  v_month text := to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM');
  v_clients json; v_quotes json; v_sale json; v_installs json; v_purch json; v_stock json; v_tasks json;
  v_pcos  text[]; v_icos text[]; v_tcos text[];
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  v_sales := public.sys_crm_level();
  v_inst  := public.sys_lvl('tuya-suez', 'installs');
  select coalesce(array_agg(c.id) filter (where public.sys_can(c.id, 'purchasing', 'view')), '{}'),
         coalesce(array_agg(c.id) filter (where public.sys_can(c.id, 'inventory', 'view')), '{}'),
         coalesce(array_agg(c.id) filter (where public.sys_can(c.id, 'tasks', 'view')), '{}')
    into v_pcos, v_icos, v_tcos from public.sys_companies c where c.active;

  if v_sales > 0 then
    with mine as (
      select l.status::text as st, l.next_follow_up::text as nf,
             public.sys_crm_owner_email(l.assigned_to::text) is null and nullif(btrim(coalesce(l.created_by::text, '')), '') is null as orphan
        from public.sys_l_leads l where public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text)
    )
    select json_build_object(
      'total', count(*), 'open', count(*) filter (where st not in ('won','lost')),
      'won', count(*) filter (where st = 'won'),
      'followups_today', count(*) filter (where st not in ('won','lost') and nf = v_today),
      'followups_late', count(*) filter (where st not in ('won','lost') and nf < v_today),
      'unassigned', case when v_admin then count(*) filter (where orphan) else null end) into v_clients from mine;

    with q as (
      select q.id::text as id, q.status::text as st, coalesce(q.total, 0)::numeric as total, q.discount_status::text as ds
        from public.sys_l_quotations q left join public.sys_l_leads l on l.id::text = q.lead_id::text
       where v_admin or lower(coalesce(q.created_by::text, '')) = v_me
          or (l.id is not null and public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text))
    )
    select json_build_object(
      'open', count(*) filter (where st in ('draft','sent')), 'open_value', coalesce(sum(total) filter (where st in ('draft','sent')), 0),
      'sent', count(*) filter (where st = 'sent'), 'draft', count(*) filter (where st = 'draft'),
      'accepted_no_sale', count(*) filter (where st = 'accepted' and not exists (select 1 from public.sys_sales_orders o where o.quotation_id = q.id)),
      'discount_pending', case when v_sales >= 3 then (select count(*) from public.sys_l_quotations x where x.discount_status::text = 'pending' and x.status::text = 'draft') else null end)
      into v_quotes from q;

    with o as (select o.* from public.sys_sales_orders o where o.status <> 'cancelled' and public.sys_sale_can_see(o.created_by, o.lead_id))
    select json_build_object(
      'count', (select count(*) from o), 'total', (select coalesce(sum(total), 0) from o), 'paid', (select coalesce(sum(paid), 0) from o),
      'due', (select coalesce(sum(total - paid), 0) from o), 'due_count', (select count(*) from o where total > paid),
      'month_sales', (select coalesce(sum(total), 0) from o where to_char(o.created_at at time zone 'Africa/Cairo', 'YYYY-MM') = v_month),
      'month_collected', (select coalesce(sum(p.amount), 0) from public.sys_sales_payments p join o on o.id = p.order_id
                           where to_char(p.paid_on, 'YYYY-MM') = v_month)) into v_sale;
  end if;

  if v_inst > 0 then
    select json_build_object(
      'pending', count(*) filter (where i.status::text = 'pending'), 'in_progress', count(*) filter (where i.status::text = 'in_progress'),
      'today', count(*) filter (where i.status::text <> 'cancelled' and i.scheduled_date::text = v_today),
      'late', count(*) filter (where i.status::text in ('pending','in_progress') and i.scheduled_date::text < v_today),
      'no_technician', count(*) filter (where i.status::text in ('pending','in_progress') and coalesce(btrim(i.technician::text), '') = ''))
      into v_installs from public.sys_l_installations i;
  end if;

  if array_length(v_pcos, 1) > 0 then
    select json_build_object(
      'not_received', count(*) filter (where p.received_at is null), 'due', coalesce(sum(p.total - p.paid), 0),
      'due_count', count(*) filter (where p.total > p.paid),
      'month_total', coalesce(sum(p.total) filter (where to_char(p.purchase_date, 'YYYY-MM') = v_month), 0))
      into v_purch from public.sys_purchases p where p.status = 'open' and p.company = any(v_pcos);
  end if;

  if array_length(v_icos, 1) > 0 then
    with s as (
      select i.name, i.unit, i.min_qty, (select coalesce(sum(st.qty), 0) from public.sys_stock st where st.item_id = i.id) as qty
        from public.sys_items i where i.active and i.company = any(v_icos)
    )
    select json_build_object(
      'items', (select count(*) from s), 'qty', (select coalesce(sum(qty), 0) from s),
      'zero', (select count(*) from s where qty = 0),
      'low', (select count(*) from s where min_qty is not null and qty <= min_qty),
      'low_list', coalesce((select json_agg(json_build_object('name', x.name, 'qty', x.qty, 'min_qty', x.min_qty, 'unit', x.unit))
                   from (select * from s where min_qty is not null and qty <= min_qty order by qty, name limit 6) x), '[]'::json)) into v_stock;
  end if;

  if array_length(v_tcos, 1) > 0 then
    select json_build_object(
      'open', count(*) filter (where t.assignee = v_me and t.status in ('new','doing','blocked')),
      'late', count(*) filter (where t.assignee = v_me and t.status in ('new','doing','blocked') and t.due_at < now()),
      'today', count(*) filter (where t.assignee = v_me and t.status in ('new','doing','blocked') and t.due_at >= now()
                                and to_char(t.due_at at time zone 'Africa/Cairo', 'YYYY-MM-DD') = v_today),
      'blocked', count(*) filter (where t.assignee = v_me and t.status = 'blocked'),
      'to_approve', count(*) filter (where t.assigned_by = v_me and t.status = 'review'),
      'team_late', case when v_admin then count(*) filter (where t.status in ('new','doing','blocked') and t.due_at < now()) else null end)
      into v_tasks from public.sys_tasks t where t.company = any(v_tcos);
  end if;

  return json_build_object('name', public.sys_name_of(v_me), 'is_admin', v_admin, 'today', v_today, 'finance', public.sys_finance_can(),
    'clients', v_clients, 'quotes', v_quotes, 'sales', v_sale, 'installs', v_installs, 'purchases', v_purch, 'stock', v_stock, 'tasks', v_tasks);
end;
$$;
revoke execute on function public.sys_dashboard() from public, anon;
grant execute on function public.sys_dashboard() to authenticated;

-- #####################################################################################
-- ## from AIX migration 120_sys_push_keys.sql
-- #####################################################################################
create or replace function public.sys_push_public_key()
returns text language sql stable security definer set search_path = '' as $$
  select c.value from public.sys_config c where c.key = 'vapid_public';
$$;
revoke execute on function public.sys_push_public_key() from public, anon;
grant execute on function public.sys_push_public_key() to authenticated;

create or replace function public.sys_push_dispatch(p_id uuid)
returns void language plpgsql security definer set search_path = '' as $$
declare
  v_n      record;
  v_url    text;
  v_secret text;
  v_pub    text;
  v_priv   text;
  v_subs   jsonb;
begin
  if to_regproc('net.http_post') is null then return; end if;
  select c.value into v_url    from public.sys_config c where c.key = 'push_url';
  select c.value into v_secret from public.sys_config c where c.key = 'push_secret';
  select c.value into v_pub    from public.sys_config c where c.key = 'vapid_public';
  select c.value into v_priv   from public.sys_config c where c.key = 'vapid_private';
  if coalesce(btrim(v_url), '') = '' then return; end if;
  select * into v_n from public.sys_notifications n where n.id = p_id;
  if not found then return; end if;
  select coalesce(jsonb_agg(jsonb_build_object('endpoint', s.endpoint, 'p256dh', s.p256dh, 'auth', s.auth)), '[]'::jsonb)
    into v_subs from public.sys_push_subs s where s.email = v_n.email;
  if v_subs = '[]'::jsonb then return; end if;
  execute 'select net.http_post(url := $1, body := $2, headers := $3)'
    using btrim(v_url),
          jsonb_build_object(
            'notification', jsonb_build_object('id', v_n.id, 'company', v_n.company, 'kind', v_n.kind,
                                               'title', v_n.title, 'body', v_n.body, 'ref', v_n.ref, 'url', '/system/'),
            'subscriptions', v_subs,
            'vapid', jsonb_build_object('publicKey', btrim(coalesce(v_pub, '')), 'privateKey', btrim(coalesce(v_priv, '')))),
          jsonb_build_object('Content-Type', 'application/json', 'x-sys-push-secret', btrim(coalesce(v_secret, '')));
exception when others then
  return;
end;
$$;
revoke execute on function public.sys_push_dispatch(uuid) from public, anon, authenticated;

-- #####################################################################################
-- ## from AIX migration 121_sys_team_activity.sql
-- #####################################################################################
alter table public.sys_tasks add column if not exists seen_at timestamptz;

-- ---------- (1) «اتشافت» ----------
-- same as 116 + seen_at; no longer «stable»: the first open by the assignee writes seen_at
create or replace function public.sys_task_get(p_id uuid)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_role text := public.sys_task_role(p_id);
  v_me   text := public.sys_my_email();
  v_out  json;
begin
  if v_role is null then raise exception 'not allowed'; end if;
  update public.sys_tasks t set seen_at = now() where t.id = p_id and t.assignee = v_me and t.seen_at is null;
  select json_build_object(
           'id', t.id, 'company', t.company, 'company_name', public.sys_company_label(t.company),
           'title', t.title, 'details', t.details,
           'assignee', t.assignee, 'assignee_name', public.sys_name_of(t.assignee),
           'assigned_by', t.assigned_by, 'assigned_by_name', public.sys_name_of(t.assigned_by),
           'due_at', t.due_at, 'priority', t.priority, 'important', t.important, 'status', t.status,
           'blocked_reason', t.blocked_reason, 'proof_photo', t.proof_photo,
           'done_by', t.done_by, 'done_at', t.done_at, 'approved_by', t.approved_by, 'approved_at', t.approved_at,
           'created_at', t.created_at, 'updated_at', t.updated_at, 'my_role', v_role, 'seen_at', t.seen_at,
           'overdue', (t.status in ('new','doing','blocked') and t.due_at is not null and t.due_at < now()),
           'comments', coalesce((select json_agg(json_build_object('id', k.id, 'at', k.at, 'by', k.by_email,
                                   'by_name', public.sys_name_of(k.by_email), 'kind', k.kind, 'body', k.body) order by k.at)
                                   from public.sys_task_comments k where k.task_id = t.id), '[]'::json))
    into v_out from public.sys_tasks t where t.id = p_id;
  return v_out;
end;
$$;
revoke execute on function public.sys_task_get(uuid) from public, anon;
grant execute on function public.sys_task_get(uuid) to authenticated;

-- ---------- (2) المهام في الرئيسية ----------
create or replace function public.sys_tasks_overview()
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_admin boolean;
  v_sent  json;
  v_team  json;
  v_appr  json;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  perform public.sys_tasks_scan_overdue();

  with base as (
    select t.*, c.name as company_name,
           (t.status in ('new','doing','blocked') and t.due_at is not null and t.due_at < now()) as late
      from public.sys_tasks t join public.sys_companies c on c.id = t.company and c.active
     where t.status not in ('done','cancelled') or coalesce(t.done_at, t.updated_at) > now() - interval '7 days'
  ), rowj as (
    select b.*, json_build_object('id', b.id, 'title', b.title, 'company_name', b.company_name,
             'assignee', b.assignee, 'assignee_name', public.sys_name_of(b.assignee),
             'assigned_by', b.assigned_by, 'assigned_by_name', public.sys_name_of(b.assigned_by),
             'status', b.status, 'due_at', b.due_at, 'overdue', b.late, 'seen_at', b.seen_at, 'done_at', b.done_at,
             'important', b.important, 'blocked_reason', b.blocked_reason, 'updated_at', b.updated_at) as j,
           -- problems first, then the open ones by due date, then the closed ones
           case when b.status = 'review' then 0 when b.late or b.status = 'blocked' then 1 when b.status in ('new','doing') then 2 else 3 end as rk
      from base b
  )
  select
    (select json_build_object(
       'total', count(*), 'seen', count(*) filter (where seen_at is not null),
       'unseen', count(*) filter (where seen_at is null and status in ('new','doing','blocked')),
       'doing', count(*) filter (where status = 'doing'), 'done', count(*) filter (where status = 'done'),
       'review', count(*) filter (where status = 'review'), 'late', count(*) filter (where late),
       'blocked', count(*) filter (where status = 'blocked'),
       'rows', coalesce((select json_agg(x.j order by x.rk, x.due_at nulls last, x.created_at desc) from (select * from rowj r2
                          where r2.assigned_by = v_me and r2.assignee <> v_me order by r2.rk, r2.due_at nulls last limit 60) x), '[]'::json))
       from rowj r where r.assigned_by = v_me and r.assignee <> v_me),
    case when v_admin then (select json_build_object(
       'total', count(*), 'open', count(*) filter (where status in ('new','doing','blocked','review')),
       'unseen', count(*) filter (where seen_at is null and status in ('new','doing','blocked') and assignee <> assigned_by),
       'late', count(*) filter (where late), 'blocked', count(*) filter (where status = 'blocked'),
       'done', count(*) filter (where status = 'done'),
       'rows', coalesce((select json_agg(x.j order by x.rk, x.due_at nulls last, x.created_at desc) from (select * from rowj r2
                          order by r2.rk, r2.due_at nulls last limit 80) x), '[]'::json))
       from rowj r) end,
    coalesce((select json_agg(r.j order by r.updated_at) from rowj r
               where r.status = 'review' and (r.assigned_by = v_me or v_admin or public.sys_can(r.company, 'tasks', 'approve'))), '[]'::json)
    into v_sent, v_team, v_appr;
  return json_build_object('sent', v_sent, 'team', v_team, 'to_approve', v_appr, 'is_admin', v_admin);
end;
$$;
revoke execute on function public.sys_tasks_overview() from public, anon;
grant execute on function public.sys_tasks_overview() to authenticated;

-- ---------- (3) نشاط الفريق ----------
create or replace function public.sys_range_start(p_range text)
returns timestamptz language sql stable set search_path = '' as $$
  select case coalesce(p_range, 'today')
    when 'week'  then ((now() at time zone 'Africa/Cairo')::date - 6)::timestamp at time zone 'Africa/Cairo'
    when 'month' then ((now() at time zone 'Africa/Cairo')::date - 29)::timestamp at time zone 'Africa/Cairo'
    else ((now() at time zone 'Africa/Cairo')::date)::timestamp at time zone 'Africa/Cairo' end;
$$;
revoke execute on function public.sys_range_start(text) from public, anon, authenticated;

-- one person's actions since p_since, newest first (p_limit null = all). kind: followup | lead | quote | task_done | move | other
-- Every source is read on its own, so a missing old column only drops that source (it never breaks the feed).
create or replace function public.sys_person_feed(p_email text, p_since timestamptz, p_limit int default null)
returns table (at timestamptz, kind text, summary text, route text)
language plpgsql stable security definer set search_path = '' as $$
declare
  v_e   text := lower(btrim(coalesce(p_email, '')));
  v_all jsonb := '[]'::jsonb;
  v_p   jsonb;
begin
  if v_e = '' then return; end if;
  -- system actions (the ones that also live in a table below are skipped here, so nothing is counted twice)
  begin
    select coalesce(jsonb_agg(jsonb_build_object('at', a.at,
             'kind', case when a.action = 'task.status' and a.details ->> 'to' in ('done','review') then 'task_done'
                          when a.action like 'sale.%' or a.action like 'crm.%' then 'sales' else split_part(a.action, '.', 1) end,
             'summary', case when a.action like 'task.%' then coalesce(a.details ->> 'summary', a.action) || ' — «' || coalesce(a.details ->> 'title', '') || '»'
                             else coalesce(a.details ->> 'summary', a.action) end,
             'route', case when a.action like 'task.%' then 'task/' || a.target when a.action like 'crm.lead.%' then 'lead/' || a.target
                           when a.action like 'crm.quote.%' then 'quote/' || a.target when a.action like 'sale.%' then 'sale/' || a.target
                           when a.action like 'purchase.%' then 'purchase/' || a.target when a.action like 'inst.%' then 'install/' || a.target end)), '[]'::jsonb)
      into v_p from public.sys_audit a
     where lower(a.actor) = v_e and a.at >= p_since
       and a.action not in ('crm.followup','crm.lead.create','crm.quote.create','crm.quote.lines_replaced','crm.interaction','legacy.import')
       and a.action not like 'stock.%' and a.action not like 'crm.task.%';
    v_all := v_all || v_p;
  exception when others then null;
  end;
  begin   -- follow-ups (old CRM + system); the old CRM sometimes wrote a name instead of an email
    select coalesce(jsonb_agg(jsonb_build_object('at', u.created_at, 'kind', 'followup',
             'summary', 'متابعة على «' || coalesce(l.name::text, '') || '»: ' || left(coalesce(u.note::text, ''), 90), 'route', 'lead/' || u.lead_id::text)), '[]'::jsonb)
      into v_p from public.sys_l_follow_ups u left join public.sys_l_leads l on l.id::text = u.lead_id::text
     where u.created_at >= p_since and public.sys_crm_owner_email(u.done_by::text) = v_e;
    v_all := v_all || v_p;
  exception when others then null;
  end;
  begin   -- calls / visits logged by the old CRM's task form
    select coalesce(jsonb_agg(jsonb_build_object('at', i.created_at, 'kind', 'followup',
             'summary', case i.channel::text when 'call' then 'مكالمة' when 'whatsapp' then 'واتساب' when 'visit' then 'زيارة' when 'email' then 'إيميل' else 'تواصل' end
                        || ' مع «' || coalesce(l.name::text, '') || '»'
                        || coalesce(' — ' || case i.outcome::text when 'interested' then 'مهتم' when 'wants_visit' then 'عايز معاينة' when 'thinking' then 'بيفكر'
                             when 'not_interested' then 'مش مهتم' when 'not_now' then 'مش دلوقتي' when 'no_answer' then 'مردش' end, ''),
             'route', 'lead/' || i.lead_id::text)), '[]'::jsonb)
      into v_p from public.sys_l_interactions i left join public.sys_l_leads l on l.id::text = i.lead_id::text
     where i.created_at >= p_since and public.sys_crm_owner_email(i.done_by::text) = v_e;
    v_all := v_all || v_p;
  exception when others then null;
  end;
  begin
    select coalesce(jsonb_agg(jsonb_build_object('at', l.created_at, 'kind', 'lead', 'summary', 'عميل جديد «' || l.name::text || '»', 'route', 'lead/' || l.id::text)), '[]'::jsonb)
      into v_p from public.sys_l_leads l where l.created_at >= p_since and public.sys_crm_owner_email(l.created_by::text) = v_e;
    v_all := v_all || v_p;
  exception when others then null;
  end;
  begin
    select coalesce(jsonb_agg(jsonb_build_object('at', q.created_at, 'kind', 'quote',
             'summary', 'عرض سعر ' || coalesce(q.quote_number::text, '') || ' لـ «' || coalesce(q.client_name::text, '') || '» — '
                        || coalesce(trim_scale(q.total::numeric)::text, '0') || ' ج', 'route', 'quote/' || q.id::text)), '[]'::jsonb)
      into v_p from public.sys_l_quotations q where q.created_at >= p_since and lower(btrim(coalesce(q.created_by::text, ''))) = v_e;
    v_all := v_all || v_p;
  exception when others then null;
  end;
  begin
    select coalesce(jsonb_agg(jsonb_build_object('at', m.at, 'kind', 'move',
             'summary', case m.kind when 'in' then 'وارد ' when 'out' then 'صادر ' when 'adjust' then 'تسوية جرد ' when 'transfer_in' then 'تحويل وارد ' else 'تحويل ' end
                        || trim_scale(abs(m.qty))::text || ' «' || coalesce(i.name, '') || '»'
                        || coalesce(' — ' || case split_part(m.ref, ':', 1) when 'purchase' then 'شراء ' || split_part(m.ref, ':', 2)
                             when 'sale' then 'بيعة ' || split_part(m.ref, ':', 2) when 'install' then 'تركيب' when 'count' then 'جرد' end, ''),
             'route', null)), '[]'::jsonb)
      into v_p from public.sys_moves m join public.sys_items i on i.id = m.item_id
     where m.at >= p_since and lower(m.by_email) = v_e and coalesce(m.ref, '') not in ('STOCK30-11-2026','legacy-import')
       and m.kind <> 'transfer_in';   -- a transfer is one action (two rows)
    v_all := v_all || v_p;
  exception when others then null;
  end;
  begin   -- the old CRM's client tasks, closed
    select coalesce(jsonb_agg(jsonb_build_object('at', t.done_at, 'kind', 'task_done',
             'summary', 'قفل مهمة عميل «' || coalesce(t.title::text, '') || '»', 'route', case when t.lead_id is null then null else 'lead/' || t.lead_id::text end)), '[]'::jsonb)
      into v_p from public.sys_l_tasks t
     where t.status::text <> 'open' and t.done_at >= p_since and public.sys_crm_owner_email(t.done_by::text) = v_e;
    v_all := v_all || v_p;
  exception when others then null;
  end;
  return query
    select (x ->> 'at')::timestamptz, x ->> 'kind', x ->> 'summary', x ->> 'route'
      from jsonb_array_elements(v_all) x
     order by (x ->> 'at')::timestamptz desc
     limit p_limit;
end;
$$;
revoke execute on function public.sys_person_feed(text, timestamptz, int) from public, anon, authenticated;

-- p_range: today | week | month. One card per person who works in the system (admins, anyone with a permission, the old team list).
create or replace function public.sys_team_activity(p_range text default 'today')
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_since timestamptz := public.sys_range_start(p_range);
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return json_build_object('range', coalesce(p_range, 'today'), 'since', v_since, 'people', coalesce((
    select json_agg(p.j order by p.total desc, p.last_at desc nulls last, p.name) from (
      select x.e, public.sys_name_of(x.e) as name, c.total, l.last_at,
             json_build_object('email', x.e, 'name', public.sys_name_of(x.e), 'counts', c.j, 'total', c.total,
               'last_at', l.last_at, 'last', l.items) as j
        from (select a.email as e from public.sys_admins a
              union select pm.email from public.sys_permissions pm
              union select lower(btrim(t.email::text)) from public.sys_l_team_members t where coalesce(btrim(t.email::text), '') like '%@%') x
        cross join lateral (
          select count(*) as total, json_build_object(
                   'followup', count(*) filter (where f.kind = 'followup'), 'lead', count(*) filter (where f.kind = 'lead'),
                   'quote', count(*) filter (where f.kind = 'quote'), 'task_done', count(*) filter (where f.kind = 'task_done'),
                   'move', count(*) filter (where f.kind = 'move'), 'total', count(*)) as j
            from public.sys_person_feed(x.e, v_since, null) f) c
        cross join lateral (
          select max(f.at) as last_at, coalesce(json_agg(json_build_object('at', f.at, 'kind', f.kind, 'summary', f.summary, 'route', f.route) order by f.at desc), '[]'::json) as items
            from public.sys_person_feed(x.e, now() - interval '60 days', 5) f) l
    ) p), '[]'::json));
end;
$$;
revoke execute on function public.sys_team_activity(text) from public, anon;
grant execute on function public.sys_team_activity(text) to authenticated;

create or replace function public.sys_person_activity(p_email text, p_range text default 'week')
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_e     text := lower(btrim(coalesce(p_email, '')));
  v_since timestamptz := public.sys_range_start(p_range);
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return json_build_object('email', v_e, 'name', public.sys_name_of(v_e), 'range', coalesce(p_range, 'week'), 'since', v_since,
    'counts', (select json_build_object('followup', count(*) filter (where f.kind = 'followup'), 'lead', count(*) filter (where f.kind = 'lead'),
                 'quote', count(*) filter (where f.kind = 'quote'), 'task_done', count(*) filter (where f.kind = 'task_done'),
                 'move', count(*) filter (where f.kind = 'move'), 'total', count(*)) from public.sys_person_feed(v_e, v_since, null) f),
    'items', coalesce((select json_agg(json_build_object('at', f.at, 'kind', f.kind, 'summary', f.summary, 'route', f.route) order by f.at desc)
                        from public.sys_person_feed(v_e, v_since, 400) f), '[]'::json));
end;
$$;
revoke execute on function public.sys_person_activity(text, text) from public, anon;
grant execute on function public.sys_person_activity(text, text) to authenticated;

-- ---------- (4) كارت المخزن في الرئيسية ----------
-- inventory = view (admins: always). Opening-stock moves are not shown in «آخر الحركات».
create or replace function public.sys_stock_overview(p_company text default 'tuya-suez')
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_can(p_company, 'inventory', 'view') then raise exception 'not allowed'; end if;
  return (with s as (
      select i.id, i.name, i.unit, coalesce(nullif(btrim(i.category), ''), 'أخرى') as cat, i.min_qty,
             (select coalesce(sum(st.qty), 0) from public.sys_stock st where st.item_id = i.id) as qty
        from public.sys_items i where i.company = p_company and i.active
    )
    select json_build_object(
      'company', p_company,
      'items', (select count(*) from s), 'qty', (select coalesce(sum(qty), 0) from s),
      'zero', (select count(*) from s where qty = 0),
      'low', (select count(*) from s where min_qty is not null and qty <= min_qty),
      'by_category', coalesce((select json_agg(json_build_object('category', c.cat, 'items', c.n, 'qty', c.q) order by c.q desc, c.cat)
                                from (select cat, count(*) as n, sum(qty) as q from s group by cat) c), '[]'::json),
      'top', coalesce((select json_agg(json_build_object('id', t.id, 'name', t.name, 'qty', t.qty, 'unit', t.unit) order by t.qty desc, t.name)
                        from (select * from s where qty > 0 order by qty desc, name limit 10) t), '[]'::json),
      'moves', coalesce((select json_agg(json_build_object('at', m.at, 'kind', m.kind, 'qty', m.qty, 'item_id', m.item_id, 'item', i.name,
                          'ref', m.ref, 'note', m.note, 'by_name', public.sys_name_of(m.by_email)) order by m.at desc)
                          from (select * from public.sys_moves m where m.company = p_company and coalesce(m.ref, '') not in ('STOCK30-11-2026','legacy-import')
                                   and m.kind <> 'transfer_in' order by m.at desc limit 8) m
                          join public.sys_items i on i.id = m.item_id), '[]'::json)));
end;
$$;
revoke execute on function public.sys_stock_overview(text) from public, anon;
grant execute on function public.sys_stock_overview(text) to authenticated;

-- #####################################################################################
-- ## from AIX migration 122_sys_ai_capture.sql
-- #####################################################################################
-- =====================================================================================
-- 1) tables
-- =====================================================================================
create table if not exists public.sys_ai_jobs (
  id          uuid primary key default gen_random_uuid(),
  email       text not null,
  kind        text not null check (kind in ('invoice','voice')),
  hint        text,
  model       text,
  status      text not null default 'pending' check (status in ('pending','done','error')),
  request_id  bigint,
  bytes       int,
  result      jsonb,
  error       text,
  created_at  timestamptz not null default now(),
  finished_at timestamptz
);
create index if not exists sys_ai_jobs_email_idx on public.sys_ai_jobs (email, created_at desc);
create index if not exists sys_ai_jobs_created_idx on public.sys_ai_jobs (created_at desc);

create table if not exists public.sys_purchase_docs (
  id          uuid primary key default gen_random_uuid(),
  purchase_id uuid not null references public.sys_purchases(id),
  image       text not null check (image like 'data:image/%' and length(image) <= 2000000),
  ai_job      uuid references public.sys_ai_jobs(id),
  created_by  text,
  created_at  timestamptz not null default now()
);
create index if not exists sys_purchase_docs_purchase_idx on public.sys_purchase_docs (purchase_id);

create table if not exists public.sys_balance_moves (
  id         bigint generated always as identity primary key,
  balance_id uuid not null references public.sys_balances(id),
  amount     numeric not null check (amount <> 0),          -- + إيراد / − مصروف
  note       text not null check (btrim(note) <> ''),
  amount_after numeric not null,
  source     text not null default 'manual' check (source in ('manual','voice')),
  ai_job     uuid references public.sys_ai_jobs(id),
  by_email   text not null,
  at         timestamptz not null default now()
);
create index if not exists sys_balance_moves_at_idx on public.sys_balance_moves (at desc);

alter table public.sys_ai_jobs       enable row level security;
alter table public.sys_purchase_docs enable row level security;
alter table public.sys_balance_moves enable row level security;
revoke all on public.sys_ai_jobs, public.sys_purchase_docs, public.sys_balance_moves from anon, authenticated;

-- =====================================================================================
-- 2) Gemini through pg_net
-- =====================================================================================
create or replace function public.sys_ai_cfg(p_key text, p_default text)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce((select nullif(btrim(c.value), '') from public.sys_config c where c.key = p_key), p_default);
$$;
revoke execute on function public.sys_ai_cfg(text, text) from public, anon, authenticated;

-- invoice: purchasing = edit somewhere. voice: anything it can turn into a draft (purchase, follow-up, task, money).
create or replace function public.sys_ai_can(p_kind text)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare v_pur boolean;
begin
  select exists (select 1 from public.sys_companies c where c.active and public.sys_can(c.id, 'purchasing', 'edit')) into v_pur;
  if p_kind = 'invoice' then return v_pur; end if;
  if p_kind = 'voice' then
    return v_pur or public.sys_crm_level() >= 2 or public.sys_finance_can()
        or exists (select 1 from public.sys_companies c where c.active and public.sys_can(c.id, 'tasks', 'view'));
  end if;
  return false;
end;
$$;
revoke execute on function public.sys_ai_can(text) from public, anon, authenticated;

-- the instruction sent with the photo / voice note. Only what the caller may use goes in (accounts only for finance viewers).
create or replace function public.sys_ai_prompt(p_kind text, p_hint text, p_ctx jsonb)
returns text language plpgsql stable security definer set search_path = '' as $$
begin
  if p_kind = 'invoice' then
    return 'You read a photo of a supplier invoice / receipt for Tuya Suez, a smart-home company in Egypt. Prices are in Egyptian pounds.'
      || E'\nReturn ONLY one JSON object, no markdown, exactly this shape:'
      || E'\n{"supplier": string|null, "date": "YYYY-MM-DD"|null, "invoice_ref": string|null,'
      || E'\n "items": [{"name": string, "qty": number, "unit_price": number|null}], "shipping": number|null, "total": number|null, "notes": string|null}'
      || E'\nRules: copy item names as written (Arabic or English). qty and prices are plain numbers (no commas, no currency).'
      || E'\nIf a line only shows a line total, put unit_price = line total / qty. Never invent anything you cannot read: use null.'
      || E'\nIf the photo is not an invoice, return {"supplier": null, "items": [], "notes": "not an invoice"}.';
  end if;
  return 'You get a short voice note in Egyptian Arabic from an employee of Tuya Suez (smart-home company in Egypt).'
    || E'\nToday is ' || to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD (Day)') || ', Cairo time.'
    || case when coalesce(p_hint, '') <> '' then E'\nThe user pressed the microphone on the «' || p_hint || E'» screen, so prefer type "' || p_hint || '".' else '' end
    || E'\n1) Transcribe it word for word in Arabic. 2) Decide what it is: '
    || E'\n  "purchase" = we bought goods from a supplier; "money" = money in or out of one of our accounts (income or expense);'
    || E'\n  "followup" = a call / visit / news about a client; "task" = asking someone to do something; "unknown" = none of these.'
    || E'\nFor money: «دخل، إيراد، استلمت، حصّلت، جالنا» = "in"; «صرفت، دفعت، مصروف، اشترينا، خرج» = "out".'
    || coalesce(E'\nOur accounts (use one of these names exactly when it is clear): ' || (p_ctx ->> 'accounts'), '')
    || coalesce(E'\nTeam members (use one of these names exactly for a task): ' || (p_ctx ->> 'people'), '')
    || E'\nReturn ONLY one JSON object, no markdown, exactly this shape (fill only the object of the chosen type, the others null):'
    || E'\n{"transcript": string, "type": "purchase"|"money"|"followup"|"task"|"unknown",'
    || E'\n "money": {"account": string|null, "direction": "in"|"out", "amount": number, "note": string}|null,'
    || E'\n "purchase": {"supplier": string|null, "items": [{"name": string, "qty": number, "unit_price": number|null}], "shipping": number|null, "paid": number|null}|null,'
    || E'\n "followup": {"client": string|null, "phone": string|null, "note": string, "next_date": "YYYY-MM-DD"|null}|null,'
    || E'\n "task": {"assignee": string|null, "title": string, "details": string|null, "due_date": "YYYY-MM-DD"|null, "due_time": "HH:MM"|null}|null}'
    || E'\nNumbers are plain numbers in Egyptian pounds («ألفين ونص» = 2500). Never invent: use null when it was not said.';
end;
$$;
revoke execute on function public.sys_ai_prompt(text, text, jsonb) from public, anon, authenticated;

-- p_kind: invoice (p_mime image/jpeg|png|webp) | voice (audio/wav|webm|ogg|mp3|aac|m4a). p_data: base64 without the data: prefix.
-- p_hint (voice): 'money' | 'purchase' | 'followup' | 'task' — the screen the mic was pressed on.
create or replace function public.sys_ai_start(p_kind text, p_mime text, p_data text, p_hint text default null)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me     text := public.sys_my_email();
  v_key    text := public.sys_ai_cfg('gemini_api_key', null);
  v_model  text := public.sys_ai_cfg('gemini_model', 'gemini-3.8-flash');
  v_lim_u  int  := public.sys_ai_cfg('ai_daily_limit_user', '40')::int;
  v_lim_t  int  := public.sys_ai_cfg('ai_daily_limit_total', '400')::int;
  v_day    timestamptz := ((now() at time zone 'Africa/Cairo')::date)::timestamp at time zone 'Africa/Cairo';
  v_used   int;
  v_all    int;
  v_ctx    jsonb := '{}'::jsonb;
  v_hint   text := nullif(btrim(coalesce(p_hint, '')), '');
  v_body   jsonb;
  v_req    bigint;
  v_id     uuid;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  if p_kind is null or p_kind not in ('invoice','voice') then raise exception 'bad kind'; end if;
  if not public.sys_ai_can(p_kind) then raise exception 'not allowed'; end if;
  if p_kind = 'invoice' and coalesce(p_mime, '') not in ('image/jpeg','image/png','image/webp') then raise exception 'bad file type'; end if;
  if p_kind = 'voice' and coalesce(p_mime, '') not in ('audio/wav','audio/webm','audio/ogg','audio/mp3','audio/mpeg','audio/aac','audio/m4a','audio/flac') then raise exception 'bad file type'; end if;
  if v_hint is not null and v_hint not in ('money','purchase','followup','task') then v_hint := null; end if;
  if coalesce(length(p_data), 0) < 100 then raise exception 'empty file'; end if;
  if length(p_data) > 6000000 then raise exception 'file too big'; end if;
  if p_data !~ '^[A-Za-z0-9+/=\s]+$' then raise exception 'bad file'; end if;
  if v_key is null then raise exception 'ai not configured'; end if;
  if to_regproc('net.http_post') is null then raise exception 'ai not available'; end if;
  perform pg_advisory_xact_lock(hashtext('sys_ai_start'));   -- the daily counters can't be raced
  select count(*) filter (where j.email = v_me), count(*) into v_used, v_all from public.sys_ai_jobs j where j.created_at >= v_day;
  if v_used >= v_lim_u then raise exception 'daily limit reached: %', v_lim_u; end if;
  if v_all >= v_lim_t then raise exception 'company daily limit reached: %', v_lim_t; end if;

  if p_kind = 'voice' then
    if public.sys_finance_can() then
      v_ctx := v_ctx || jsonb_build_object('accounts', (select string_agg('«' || b.account || '»', '، ' order by b.sort_order) from public.sys_balances b));
    end if;
    v_ctx := v_ctx || jsonb_build_object('people', (select string_agg(distinct '«' || public.sys_name_of(x.e) || '»', '، ')
                        from (select a.email as e from public.sys_admins a union select p.email from public.sys_permissions p) x));
  end if;
  v_body := jsonb_build_object(
    'contents', jsonb_build_array(jsonb_build_object('role', 'user', 'parts', jsonb_build_array(
        jsonb_build_object('text', public.sys_ai_prompt(p_kind, v_hint, v_ctx)),
        jsonb_build_object('inline_data', jsonb_build_object('mime_type', p_mime, 'data', regexp_replace(p_data, '\s', '', 'g')))))),
    'generationConfig', jsonb_build_object('responseMimeType', 'application/json', 'temperature', 0.1));
  begin
    execute 'select net.http_post(url := $1, body := $2, headers := $3, timeout_milliseconds := 90000)' into v_req
      using 'https://generativelanguage.googleapis.com/v1beta/models/' || v_model || ':generateContent', v_body,
            jsonb_build_object('Content-Type', 'application/json', 'x-goog-api-key', v_key);
  exception when undefined_function then   -- an older pg_net without the timeout argument
    execute 'select net.http_post(url := $1, body := $2, headers := $3)' into v_req
      using 'https://generativelanguage.googleapis.com/v1beta/models/' || v_model || ':generateContent', v_body,
            jsonb_build_object('Content-Type', 'application/json', 'x-goog-api-key', v_key);
  end;
  insert into public.sys_ai_jobs (email, kind, hint, model, request_id, bytes) values (v_me, p_kind, v_hint, v_model, v_req, length(p_data))
  returning id into v_id;
  return json_build_object('job', v_id, 'left_today', v_lim_u - v_used - 1);
end;
$$;
revoke execute on function public.sys_ai_start(text, text, text, text) from public, anon;
grant execute on function public.sys_ai_start(text, text, text, text) to authenticated;

-- the page asks every ~1.5s. pending -> done (result = the JSON Gemini returned) | error.
create or replace function public.sys_ai_result(p_job uuid)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  j      public.sys_ai_jobs;
  r      record;
  v_txt  text;
  v_res  jsonb;
  v_err  text;
begin
  select * into j from public.sys_ai_jobs x where x.id = p_job and x.email = public.sys_my_email() for update;
  if not found then raise exception 'not allowed'; end if;
  if j.status <> 'pending' then return json_build_object('status', j.status, 'result', j.result, 'error', j.error, 'kind', j.kind); end if;
  begin
    execute 'select status_code, content, timed_out, error_msg from net._http_response where id = $1' into r using j.request_id;
  exception when others then r := null;
  end;
  if r is null or (r.status_code is null and not coalesce(r.timed_out, false) and r.error_msg is null) then
    if j.created_at < now() - interval '2 minutes' then
      update public.sys_ai_jobs set status = 'error', error = 'timeout', finished_at = now() where id = j.id;
      return json_build_object('status', 'error', 'error', 'timeout', 'kind', j.kind);
    end if;
    return json_build_object('status', 'pending', 'kind', j.kind);
  end if;
  if coalesce(r.timed_out, false) or r.error_msg is not null then
    v_err := 'network: ' || coalesce(r.error_msg, 'timeout');
  elsif r.status_code <> 200 then
    begin v_err := 'gemini ' || r.status_code || ': ' || coalesce(r.content::jsonb #>> '{error,message}', left(r.content, 300));
    exception when others then v_err := 'gemini ' || r.status_code; end;
  else
    begin
      -- every text part of the first answer (thinking parts are skipped), then strip ```json fences if the model added them
      select string_agg(p ->> 'text', '' order by o) into v_txt
        from jsonb_array_elements(r.content::jsonb #> '{candidates,0,content,parts}') with ordinality as t(p, o)
       where p ? 'text' and coalesce((p ->> 'thought')::boolean, false) = false;
      v_txt := btrim(regexp_replace(regexp_replace(coalesce(v_txt, ''), '^\s*```(json)?', ''), '```\s*$', ''));
      v_res := v_txt::jsonb;
      if jsonb_typeof(v_res) <> 'object' then raise exception 'not an object'; end if;
    exception when others then v_err := 'unreadable answer';
    end;
  end if;
  if v_err is not null then
    update public.sys_ai_jobs set status = 'error', error = left(v_err, 500), finished_at = now() where id = j.id;
    return json_build_object('status', 'error', 'error', left(v_err, 500), 'kind', j.kind);
  end if;
  update public.sys_ai_jobs set status = 'done', result = v_res, finished_at = now() where id = j.id;
  return json_build_object('status', 'done', 'result', v_res, 'kind', j.kind);
end;
$$;
revoke execute on function public.sys_ai_result(uuid) from public, anon;
grant execute on function public.sys_ai_result(uuid) to authenticated;

-- what the buttons need to know: may I use it, is it set up, how many left today
create or replace function public.sys_ai_usage()
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_me  text := public.sys_my_email();
  v_day timestamptz := ((now() at time zone 'Africa/Cairo')::date)::timestamp at time zone 'Africa/Cairo';
  v_lim int := public.sys_ai_cfg('ai_daily_limit_user', '40')::int;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  return json_build_object('invoice', public.sys_ai_can('invoice'), 'voice', public.sys_ai_can('voice'),
    'ready', public.sys_ai_cfg('gemini_api_key', null) is not null and to_regproc('net.http_post') is not null,
    'limit', v_lim, 'used', (select count(*) from public.sys_ai_jobs j where j.email = v_me and j.created_at >= v_day));
end;
$$;
revoke execute on function public.sys_ai_usage() from public, anon;
grant execute on function public.sys_ai_usage() to authenticated;

-- =====================================================================================
-- 3) the invoice photo stays with the purchase
-- =====================================================================================
create or replace function public.sys_purchase_doc_add(p_purchase uuid, p_image text, p_ai_job uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare
  v_co text;
  v_id uuid;
begin
  select p.company into v_co from public.sys_purchases p where p.id = p_purchase;
  if v_co is null then raise exception 'purchase not found'; end if;
  if public.sys_lvl(v_co, 'purchasing') < 2 then raise exception 'not allowed'; end if;
  if coalesce(p_image, '') not like 'data:image/%' or length(p_image) > 2000000 then raise exception 'bad file'; end if;
  insert into public.sys_purchase_docs (purchase_id, image, ai_job, created_by)
  values (p_purchase, p_image, (select j.id from public.sys_ai_jobs j where j.id = p_ai_job and j.email = public.sys_my_email()), public.sys_my_email())
  returning id into v_id;
  perform public.sys_log('purchase.doc', v_co, p_purchase::text, jsonb_build_object('summary', 'صورة فاتورة اتحفظت على ' ||
    coalesce((select p.number from public.sys_purchases p where p.id = p_purchase), ''), 'ai_job', p_ai_job));
  return v_id;
end;
$$;
revoke execute on function public.sys_purchase_doc_add(uuid, text, uuid) from public, anon;
grant execute on function public.sys_purchase_doc_add(uuid, text, uuid) to authenticated;

create or replace function public.sys_purchase_docs(p_purchase uuid)
returns json language plpgsql stable security definer set search_path = '' as $$
declare v_co text;
begin
  select p.company into v_co from public.sys_purchases p where p.id = p_purchase;
  if v_co is null then raise exception 'purchase not found'; end if;
  if public.sys_lvl(v_co, 'purchasing') < 1 then raise exception 'not allowed'; end if;
  return coalesce((select json_agg(json_build_object('id', d.id, 'image', d.image, 'by_name', public.sys_name_of(d.created_by), 'at', d.created_at,
                     'from_ai', d.ai_job is not null) order by d.created_at)
                     from public.sys_purchase_docs d where d.purchase_id = p_purchase), '[]'::json);
end;
$$;
revoke execute on function public.sys_purchase_docs(uuid) from public, anon;
grant execute on function public.sys_purchase_docs(uuid) to authenticated;

-- =====================================================================================
-- 4) money: movements on an account (finance_viewers only)
-- =====================================================================================
create or replace function public.sys_balance_move_add(p_balance uuid, p_amount numeric, p_note text, p_source text default 'manual', p_ai_job uuid default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_b     public.sys_balances;
  v_after numeric;
  v_note  text := btrim(coalesce(p_note, ''));
  v_src   text := case when p_source = 'voice' then 'voice' else 'manual' end;
begin
  if not public.sys_finance_can() then raise exception 'not allowed'; end if;
  if p_amount is null or p_amount = 0 then raise exception 'amount required'; end if;
  if v_note = '' then raise exception 'note required'; end if;
  select * into v_b from public.sys_balances b where b.id = p_balance for update;
  if not found then raise exception 'account not found'; end if;
  v_after := coalesce(v_b.amount, 0) + p_amount;
  update public.sys_balances set amount = v_after, as_of = (now() at time zone 'Africa/Cairo')::date,
         source = case when p_amount > 0 then 'إيراد: ' else 'مصروف: ' end || left(v_note, 80), updated_by = v_me, updated_at = now()
   where id = p_balance;
  insert into public.sys_balance_moves (balance_id, amount, note, amount_after, source, ai_job, by_email)
  values (p_balance, p_amount, v_note, v_after, v_src,
          (select j.id from public.sys_ai_jobs j where j.id = p_ai_job and j.email = v_me), v_me);
  -- the history list of 119 keeps showing every change of the remaining amount
  insert into public.sys_balance_log (balance_id, account, amount, as_of, source, by_email)
  values (p_balance, v_b.account, v_after, (now() at time zone 'Africa/Cairo')::date,
          case when p_amount > 0 then '+' else '−' end || trim_scale(abs(p_amount))::text || ' ' || left(v_note, 80), v_me);
  return json_build_object('account', v_b.account, 'before', v_b.amount, 'amount', p_amount, 'after', v_after);
end;
$$;
revoke execute on function public.sys_balance_move_add(uuid, numeric, text, text, uuid) from public, anon;
grant execute on function public.sys_balance_move_add(uuid, numeric, text, text, uuid) to authenticated;

-- same as 119 + 'moves' (the last 20 movements)
create or replace function public.sys_balances_get()
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_finance_can() then raise exception 'not allowed'; end if;
  return json_build_object(
    'accounts', coalesce((select json_agg(json_build_object('id', b.id, 'account', b.account, 'amount', b.amount, 'as_of', b.as_of,
                  'source', b.source, 'updated_by', b.updated_by, 'updated_by_name', case when b.updated_by is null then null else public.sys_name_of(b.updated_by) end,
                  'updated_at', b.updated_at) order by b.sort_order, b.created_at) from public.sys_balances b), '[]'::json),
    'total', (select sum(b.amount) from public.sys_balances b),
    'missing', (select count(*) from public.sys_balances b where b.amount is null),
    'last_updated', (select max(b.updated_at) from public.sys_balances b),
    'viewers', coalesce((select json_agg(json_build_object('email', lower(btrim(e)), 'name', public.sys_name_of(lower(btrim(e)))))
                  from public.sys_config c, unnest(string_to_array(c.value, ',')) as e where c.key = 'finance_viewers' and btrim(e) <> ''), '[]'::json),
    'history', coalesce((select json_agg(h.j) from (select json_build_object('account', l.account, 'amount', l.amount, 'as_of', l.as_of,
                  'source', l.source, 'by_name', public.sys_name_of(l.by_email), 'at', l.at) as j
                  from public.sys_balance_log l order by l.at desc, l.id desc limit 12) h), '[]'::json),
    'moves', coalesce((select json_agg(m.j) from (select json_build_object('id', x.id, 'account', b.account, 'amount', x.amount, 'note', x.note,
                  'after', x.amount_after, 'source', x.source, 'by_name', public.sys_name_of(x.by_email), 'at', x.at) as j
                  from public.sys_balance_moves x join public.sys_balances b on b.id = x.balance_id order by x.at desc, x.id desc limit 20) m), '[]'::json));
end;
$$;
revoke execute on function public.sys_balances_get() from public, anon;
grant execute on function public.sys_balances_get() to authenticated;

-- #####################################################################################
-- ## from AIX migration 123_sys_phase3.sql
-- #####################################################################################
-- =====================================================================================
-- 1) أسامي الفريق
-- =====================================================================================
create table if not exists public.sys_names (
  email      text primary key check (email = lower(email)),
  name       text not null check (btrim(name) <> ''),
  updated_by text,
  updated_at timestamptz not null default now()
);
alter table public.sys_names enable row level security;
revoke all on public.sys_names from anon, authenticated;

-- display name: the system's own list first, then the old team list, then the first part of the email
create or replace function public.sys_name_of(p_email text)
returns text language sql stable security definer set search_path = '' as $$
  select coalesce(
    (select n.name from public.sys_names n where n.email = lower(btrim(p_email))),
    (select nullif(btrim(t.name::text), '') from public.sys_l_team_members t
      where lower(btrim(t.email::text)) = lower(btrim(p_email)) limit 1),
    split_part(coalesce(p_email, ''), '@', 1));
$$;
revoke execute on function public.sys_name_of(text) from public, anon, authenticated;

-- same as 117, plus: a name that is not in team_members is looked up in sys_names
create or replace function public.sys_crm_owner_email(p_who text)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v text := btrim(coalesce(p_who, ''));
  v_e text;
  v_n int;
begin
  if v = '' then return null; end if;
  if position('@' in v) > 0 then return lower(v); end if;
  select min(lower(btrim(t.email::text))), count(distinct lower(btrim(t.email::text))) into v_e, v_n
    from public.sys_l_team_members t where btrim(t.name::text) = v and coalesce(btrim(t.email::text), '') <> '';
  if v_n = 1 then return v_e; end if;
  if v_n = 0 then
    select min(n.email), count(*) into v_e, v_n from public.sys_names n where btrim(n.name) = v;
    if v_n = 1 then return v_e; end if;
  end if;
  return null;
end;
$$;
revoke execute on function public.sys_crm_owner_email(text) from public, anon, authenticated;

create or replace function public.sys_team_save(p_email text, p_name text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_e    text := lower(btrim(coalesce(p_email, '')));
  v_name text := btrim(coalesce(p_name, ''));
  v_old  text;
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  if v_e !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'bad email'; end if;
  if v_name = '' or length(v_name) > 80 then raise exception 'name required'; end if;
  v_old := public.sys_name_of(v_e);
  insert into public.sys_names (email, name, updated_by) values (v_e, v_name, public.sys_my_email())
  on conflict (email) do update set name = excluded.name, updated_by = excluded.updated_by, updated_at = now();
  update public.sys_l_team_members t set name = v_name where lower(btrim(t.email::text)) = v_e;
  perform public.sys_log('team.name', null, v_e, jsonb_build_object('summary', v_e || ': الاسم بقى «' || v_name || '»', 'before', v_old));
end;
$$;
revoke execute on function public.sys_team_save(text, text) from public, anon;
grant execute on function public.sys_team_save(text, text) to authenticated;

-- =====================================================================================
-- 2) «اربط بحساب قديم»
-- =====================================================================================
create or replace function public.sys_relink_candidates()
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return coalesce((select json_agg(x.j order by x.acc, x.nm) from (
    select btrim(t.name::text) as nm, exists (select 1 from auth.users u where lower(u.email) = lower(btrim(t.email::text))) as acc,
           json_build_object('name', btrim(t.name::text), 'email', nullif(lower(btrim(coalesce(t.email::text, ''))), ''),
             'has_account', exists (select 1 from auth.users u where lower(u.email) = lower(btrim(t.email::text))),
             'leads', (select count(*) from public.sys_l_leads l
                        where (coalesce(btrim(t.email::text), '') <> '' and (lower(btrim(coalesce(l.created_by::text, ''))) = lower(btrim(t.email::text))
                               or lower(btrim(coalesce(l.assigned_to::text, ''))) = lower(btrim(t.email::text))))
                           or btrim(coalesce(l.assigned_to::text, '')) = btrim(t.name::text)),
             'quotations', (select count(*) from public.sys_l_quotations q where coalesce(btrim(t.email::text), '') <> ''
                             and lower(btrim(coalesce(q.created_by::text, ''))) = lower(btrim(t.email::text)))) as j
      from public.sys_l_team_members t where coalesce(btrim(t.name::text), '') <> '') x), '[]'::json);
end;
$$;
revoke execute on function public.sys_relink_candidates() from public, anon;
grant execute on function public.sys_relink_candidates() to authenticated;

-- p_name + p_old_email pick exactly one row of team_members (p_old_email null/'' = the row has no email)
create or replace function public.sys_relink(p_new_email text, p_name text, p_old_email text default null)
returns json language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_new  text := lower(btrim(coalesce(p_new_email, '')));
  v_old  text := lower(btrim(coalesce(p_old_email, '')));
  v_name text := btrim(coalesce(p_name, ''));
  v_n    int;
  v_other text;
  v_lc   text[] := '{}';
  v_la   text[] := '{}';
  v_q    text[] := '{}';
  v_t    text[] := '{}';
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  if v_new !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'bad email'; end if;
  if not exists (select 1 from auth.users u where lower(u.email) = v_new) then raise exception 'no account with this email'; end if;
  if v_old = v_new then raise exception 'already linked'; end if;
  select count(*) into v_n from public.sys_l_team_members t
   where btrim(t.name::text) = v_name and lower(btrim(coalesce(t.email::text, ''))) = v_old;
  if v_n <> 1 then raise exception 'team member not found'; end if;
  select btrim(t.name::text) into v_other from public.sys_l_team_members t where lower(btrim(coalesce(t.email::text, ''))) = v_new limit 1;
  if v_other is not null then raise exception 'email already linked: %', v_other; end if;

  if v_old <> '' then
    with u as (update public.sys_l_leads l set created_by = v_new where lower(btrim(coalesce(l.created_by::text, ''))) = v_old returning l.id::text)
      select coalesce(array_agg(id), '{}') into v_lc from u;
    with u as (update public.sys_l_leads l set assigned_to = v_new where lower(btrim(coalesce(l.assigned_to::text, ''))) = v_old returning l.id::text)
      select coalesce(array_agg(id), '{}') into v_la from u;
    with u as (update public.sys_l_quotations q set created_by = v_new where lower(btrim(coalesce(q.created_by::text, ''))) = v_old returning q.id::text)
      select coalesce(array_agg(id), '{}') into v_q from u;
    with u as (update public.sys_l_tasks t set assigned_to = v_new where t.status::text = 'open' and lower(btrim(coalesce(t.assigned_to::text, ''))) = v_old returning t.id::text)
      select coalesce(array_agg(id), '{}') into v_t from u;
    -- the old email keeps showing the person's name on old follow-ups / calls (those rows are not touched)
    insert into public.sys_names (email, name, updated_by) values (v_old, v_name, public.sys_my_email()) on conflict (email) do nothing;
  end if;
  update public.sys_l_team_members t set email = v_new
   where btrim(t.name::text) = v_name and lower(btrim(coalesce(t.email::text, ''))) = v_old;

  v_n := (select count(distinct x) from unnest(v_lc || v_la) x);   -- a lead can match on both columns: count it once
  perform public.sys_log('identity.relink', null, v_new, jsonb_build_object(
    'summary', v_new || ' اتربط بحساب «' || v_name || '» القديم' || case when v_old <> '' then ' (' || v_old || ')' else '' end
               || ' — ' || v_n || ' عميل، ' || cardinality(v_q) || ' عرض، ' || cardinality(v_t) || ' مهمة',
    'name', v_name, 'old_email', nullif(v_old, ''), 'new_email', v_new,
    'leads_created_by', to_jsonb(v_lc), 'leads_assigned_to', to_jsonb(v_la), 'quotations_created_by', to_jsonb(v_q), 'tasks_assigned_to', to_jsonb(v_t)));
  perform public.sys_notify('tuya-suez', array[v_new], public.sys_my_email(), 'identity.relink', 'داتاك القديمة اتربطت بحسابك — Tuya Suez',
    'عملاءك وعروضك القديمة بقت ظاهرة عندك', jsonb_build_object('route', 'clients'));
  return json_build_object('name', v_name, 'leads', v_n, 'quotations', cardinality(v_q), 'tasks', cardinality(v_t));
end;
$$;
revoke execute on function public.sys_relink(text, text, text) from public, anon;
grant execute on function public.sys_relink(text, text, text) to authenticated;

-- =====================================================================================
-- 3) مهام العملاء التلقائية (public.sys_l_tasks) + نموذج المكالمة/المعاينة
-- =====================================================================================
-- p_who: null = mine | (admin) 'all' or an email
create or replace function public.sys_crm_tasks(p_who text default null)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_lv  int := public.sys_crm_level();
  v_me  text := public.sys_my_email();
  v_who text := nullif(lower(btrim(coalesce(p_who, ''))), '');
begin
  if v_lv = 0 then raise exception 'not allowed'; end if;
  if v_lv < 9 then v_who := null; end if;
  return coalesce((select json_agg(x.j order by x.due nulls last) from (
    select t.due_at as due, json_build_object('id', t.id::text, 'type', t.type, 'title', t.title, 'instructions', to_jsonb(t) ->> 'instructions',
             'due_at', t.due_at, 'assigned_to', public.sys_crm_owner_email(t.assigned_to::text),
             'assigned_name', coalesce(public.sys_name_of(public.sys_crm_owner_email(t.assigned_to::text)), t.assigned_to::text),
             'mine', public.sys_crm_owner_email(t.assigned_to::text) = v_me,
             'lead', case when l.id is null then null else json_build_object('id', l.id::text, 'name', l.name, 'phone', l.phone,
                       'area', l.area, 'status', l.status, 'unit_type', to_jsonb(l) -> 'unit_type', 'unit_stage', to_jsonb(l) -> 'unit_stage',
                       'needs', to_jsonb(l) -> 'needs', 'budget_band', to_jsonb(l) -> 'budget_band') end) as j
      from public.sys_l_tasks t left join public.sys_l_leads l on l.id::text = t.lead_id::text
     where t.status::text = 'open'
       and case when v_who = 'all' then true else public.sys_crm_owner_email(t.assigned_to::text) = coalesce(v_who, v_me) end
     order by t.due_at nulls last limit 500) x), '[]'::json);
end;
$$;
revoke execute on function public.sys_crm_tasks(text) from public, anon;
grant execute on function public.sys_crm_tasks(text) to authenticated;

-- close a task with the call / visit form. The old CRM's complete_task does the work (lead status, next task, interaction row).
-- p: {channel, outcome, note, next_at, lost_reason, area, unit_type, unit_stage, budget_band, needs[]}
create or replace function public.sys_crm_task_done(p_task text, p jsonb)
returns jsonb language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_lv  int := public.sys_crm_level();
  v_t   record;
  v_res jsonb;
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  select t.title::text as title, t.status::text as status, public.sys_crm_owner_email(t.assigned_to::text) as owner, t.lead_id::text as lead
    into v_t from public.sys_l_tasks t where t.id::text = p_task;
  if not found then raise exception 'task not found'; end if;
  if v_t.status <> 'open' then raise exception 'task is closed'; end if;
  if not (v_lv = 9 or v_t.owner = public.sys_my_email()) then raise exception 'not allowed'; end if;
  if coalesce(p ->> 'channel', '') = '' or coalesce(p ->> 'outcome', '') = '' then raise exception 'channel and outcome required'; end if;
  if length(btrim(coalesce(p ->> 'note', ''))) < 3 then raise exception 'note required'; end if;
  begin
    execute format('select to_jsonb(public.complete_task(p_task => %L, p => %L))', p_task, p::text) into v_res;
  exception when others then
    raise exception 'old crm refused: %', sqlerrm;
  end;
  perform public.sys_log('crm.task.done', 'tuya-suez', p_task, jsonb_build_object(
    'summary', 'قفل مهمة «' || coalesce(v_t.title, '') || '»', 'lead', v_t.lead, 'form', p, 'result', v_res));
  return v_res;
end;
$$;
revoke execute on function public.sys_crm_task_done(text, jsonb) from public, anon;
grant execute on function public.sys_crm_task_done(text, jsonb) to authenticated;

-- manual close for the types that have no form (do_visit, prepare_quote, collect_payment, schedule_install); admins: any type.
-- Only closes the task (status / done_at / done_by). It does NOT create a next task.
create or replace function public.sys_crm_task_close(p_task text, p_note text)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_lv  int := public.sys_crm_level();
  v_me  text := public.sys_my_email();
  v_old jsonb;
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  select to_jsonb(t) into v_old from public.sys_l_tasks t where t.id::text = p_task for update;
  if v_old is null then raise exception 'task not found'; end if;
  if v_old ->> 'status' <> 'open' then raise exception 'task is closed'; end if;
  if not (v_lv = 9 or public.sys_crm_owner_email(v_old ->> 'assigned_to') = v_me) then raise exception 'not allowed'; end if;
  if v_lv < 9 and (v_old ->> 'type') in ('first_call','follow_up','schedule_visit','quote_follow_up') then raise exception 'use the call form'; end if;
  if length(btrim(coalesce(p_note, ''))) < 3 then raise exception 'note required'; end if;
  update public.sys_l_tasks t set status = 'done', done_at = now(), done_by = v_me where t.id::text = p_task;
  perform public.sys_log('crm.task.close', 'tuya-suez', p_task, jsonb_build_object(
    'summary', 'قفل يدوي لمهمة «' || coalesce(v_old ->> 'title', '') || '» — ' || btrim(p_note), 'before', v_old, 'note', btrim(p_note)));
end;
$$;
revoke execute on function public.sys_crm_task_close(text, text) from public, anon;
grant execute on function public.sys_crm_task_close(text, text) to authenticated;

-- a call / visit on a client with no task behind it: one row in interactions + what we learned about the client.
-- Only columns that really exist in the old tables are written. The client's status is not changed here.
create or replace function public.sys_crm_interaction(p_lead text, p jsonb)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_lv   int := public.sys_crm_level();
  v_me   text := public.sys_my_email();
  v_l    record;
  v_row  jsonb;
  v_cols text;
  k      text;
  v_next text := nullif(p ->> 'next_at', '');
begin
  if v_lv < 2 then raise exception 'not allowed'; end if;
  select l.name::text as name, public.sys_crm_lead_visible(l.created_by::text, l.assigned_to::text) as ok
    into v_l from public.sys_l_leads l where l.id::text = p_lead;
  if not found then raise exception 'lead not found'; end if;
  if not v_l.ok then raise exception 'not allowed'; end if;
  if coalesce(p ->> 'channel', '') not in ('call','whatsapp','visit','email') then raise exception 'channel and outcome required'; end if;
  if coalesce(p ->> 'outcome', '') not in ('interested','wants_visit','thinking','not_interested','not_now','no_answer') then raise exception 'channel and outcome required'; end if;
  if length(btrim(coalesce(p ->> 'note', ''))) < 3 then raise exception 'note required'; end if;

  v_row := jsonb_build_object('lead_id', p_lead, 'channel', p ->> 'channel', 'outcome', p ->> 'outcome', 'note', btrim(p ->> 'note'),
                              'next_at', v_next, 'done_by', v_me, 'lost_reason', nullif(p ->> 'lost_reason', ''));
  select string_agg(quote_ident(c.column_name), ', ') into v_cols from information_schema.columns c
   where c.table_schema = 'public' and c.table_name = 'sys_l_interactions'
     and c.column_name in ('lead_id','channel','outcome','note','next_at','done_by','lost_reason') and (v_row ->> c.column_name) is not null;
  execute format('insert into public.sys_l_interactions (%s) select %s from jsonb_populate_record(null::public.sys_l_interactions, $1)', v_cols, v_cols) using v_row;

  -- what we learned about the client (only keys that were sent, only columns the leads table has)
  for k in select c.column_name::text from information_schema.columns c
            where c.table_schema = 'public' and c.table_name = 'leads'
              and c.column_name in ('area','unit_type','unit_stage','budget_band','needs','lost_reason')
              and p ? c.column_name and jsonb_typeof(p -> c.column_name) <> 'null' and (p ->> c.column_name) not in ('', '[]')
  loop
    execute format('update public.sys_l_leads l set %1$I = (jsonb_populate_record(null::public.sys_l_leads, $1)).%1$I where l.id::text = $2', k)
      using jsonb_build_object(k, p -> k), p_lead;
  end loop;
  if v_next is not null then
    update public.sys_l_leads l set next_follow_up = (v_next::timestamptz at time zone 'Africa/Cairo')::date where l.id::text = p_lead;
  end if;
  perform public.sys_log('crm.interaction', 'tuya-suez', p_lead, jsonb_build_object(
    'summary', case p ->> 'channel' when 'call' then 'مكالمة' when 'whatsapp' then 'واتساب' when 'visit' then 'زيارة' else 'إيميل' end
               || ' مع «' || coalesce(v_l.name, '') || '»', 'form', p));
end;
$$;
revoke execute on function public.sys_crm_interaction(text, jsonb) from public, anon;
grant execute on function public.sys_crm_interaction(text, jsonb) to authenticated;

-- =====================================================================================
-- 4) القرارات المعلّقة + إعدادات الأسعار (أدمن)
-- =====================================================================================
create or replace function public.sys_decisions_list()
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return coalesce((select json_agg(to_jsonb(d) || jsonb_build_object('id', d.id::text) order by d.created_at)
                     from public.sys_l_decisions d where d.status::text = 'pending'), '[]'::json);
end;
$$;
revoke execute on function public.sys_decisions_list() from public, anon;
grant execute on function public.sys_decisions_list() to authenticated;

create or replace function public.sys_decide(p_id text, p_choice text, p_comment text default null)
returns void language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_title text;
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  select d.title::text into v_title from public.sys_l_decisions d where d.id::text = p_id and d.status::text = 'pending';
  if not found then raise exception 'decision not found'; end if;
  if coalesce(p_choice, '') = '' then raise exception 'choice required'; end if;
  begin
    execute format('select public.decide(p_decision => %L, p_choice => %L, p_comment => %L)', p_id, p_choice, nullif(btrim(coalesce(p_comment, '')), ''));
  exception when others then
    raise exception 'old crm refused: %', sqlerrm;
  end;
  perform public.sys_log('crm.decision', 'tuya-suez', p_id, jsonb_build_object(
    'summary', 'قرار «' || coalesce(v_title, '') || '»: ' || split_part(p_choice, '|', 1), 'choice', p_choice, 'comment', p_comment));
end;
$$;
revoke execute on function public.sys_decide(text, text, text) from public, anon;
grant execute on function public.sys_decide(text, text, text) to authenticated;

create or replace function public.sys_price_settings_get()
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return (select json_build_object('free_price', coalesce(s.free_price, false), 'free_discount', coalesce(s.free_discount, false))
            from public.sys_l_app_settings s where s.id = 1);
end;
$$;
revoke execute on function public.sys_price_settings_get() from public, anon;
grant execute on function public.sys_price_settings_get() to authenticated;

-- null = leave that switch as it is
create or replace function public.sys_price_settings_set(p_free_price boolean default null, p_free_discount boolean default null)
returns json language plpgsql security definer set search_path = public, pg_temp as $$
declare
  v_old jsonb;
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  select jsonb_build_object('free_price', s.free_price, 'free_discount', s.free_discount) into v_old from public.sys_l_app_settings s where s.id = 1 for update;
  if v_old is null then raise exception 'settings row not found'; end if;
  update public.sys_l_app_settings s set free_price = coalesce(p_free_price, s.free_price), free_discount = coalesce(p_free_discount, s.free_discount),
         updated_at = now() where s.id = 1;
  perform public.sys_log('crm.settings', 'tuya-suez', 'app_settings', jsonb_build_object(
    'summary', 'إعدادات الأسعار: ' || concat_ws('، ',
        case when p_free_price is not null then 'السعر الحر ' || case when p_free_price then 'اتفتح' else 'اتقفل' end end,
        case when p_free_discount is not null then 'الخصم الحر ' || case when p_free_discount then 'اتفتح' else 'اتقفل' end end),
    'before', v_old));
  return public.sys_price_settings_get();
end;
$$;
revoke execute on function public.sys_price_settings_set(boolean, boolean) from public, anon;
grant execute on function public.sys_price_settings_set(boolean, boolean) to authenticated;

-- =====================================================================================
-- 5) الداشبورد الجديد
-- =====================================================================================
-- p_who (admin only): an email = that person's numbers; null = everything. Others always get their own numbers.
-- A section is null when the caller has no permission for it. No account balances here (they have their own function).
create or replace function public.sys_dash(p_who text default null)
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_admin boolean;
  v_who   text := nullif(lower(btrim(coalesce(p_who, ''))), '');
  v_eff   text;
  v_all   boolean;
  v_sales int;
  v_inst  int;
  v_today text := to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD');
  v_month text := to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM');
  v_s json; v_i json; v_p json; v_st json; v_t json;
  v_dec   int;
  v_pcos  text[]; v_icos text[]; v_tcos text[];
  v_people json;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  v_admin := public.sys_is_admin();
  if not v_admin then v_who := null; end if;
  v_eff := coalesce(v_who, v_me);
  v_all := v_admin and v_who is null;
  v_sales := public.sys_crm_level();
  v_inst  := public.sys_lvl('tuya-suez', 'installs');
  select coalesce(array_agg(c.id) filter (where public.sys_can(c.id, 'purchasing', 'view')), '{}'),
         coalesce(array_agg(c.id) filter (where public.sys_can(c.id, 'inventory', 'view')), '{}'),
         coalesce(array_agg(c.id) filter (where public.sys_can(c.id, 'tasks', 'view')), '{}')
    into v_pcos, v_icos, v_tcos from public.sys_companies c where c.active;

  if v_sales > 0 then
    with ld as (
      select l.id::text as id, l.status::text as st, l.next_follow_up::text as nf,
             (public.sys_crm_owner_email(l.assigned_to::text) is null and nullif(btrim(coalesce(l.created_by::text, '')), '') is null) as orphan,
             (lower(btrim(coalesce(l.created_by::text, ''))) = v_eff or public.sys_crm_owner_email(l.assigned_to::text) = v_eff) as mine
        from public.sys_l_leads l
    ), my as (select * from ld where v_all or mine),
    q as (
      select q.id::text as id, q.status::text as st, coalesce(q.total, 0)::numeric as total
        from public.sys_l_quotations q
       where v_all or lower(coalesce(q.created_by::text, '')) = v_eff or q.lead_id::text in (select id from ld where mine)
    ), o as (
      select o.id, o.total, o.paid, o.created_at from public.sys_sales_orders o
       where o.status <> 'cancelled'
         and (v_all or (v_sales >= 3 and v_who is null) or lower(coalesce(o.created_by, '')) = v_eff or o.lead_id in (select id from ld where mine))
    ), ct as (
      select t.due_at from public.sys_l_tasks t
       where t.status::text = 'open' and (v_all or public.sys_crm_owner_email(t.assigned_to::text) = v_eff)
    )
    select json_build_object(
      'clients', (select count(*) from my), 'clients_open', (select count(*) from my where st not in ('won','lost')),
      'won', (select count(*) from my where st = 'won'),
      'fu_today', (select count(*) from my where st not in ('won','lost') and nf = v_today),
      'fu_late', (select count(*) from my where st not in ('won','lost') and nf < v_today),
      'unassigned', case when v_all then (select count(*) from ld where orphan) else null end,
      'crm_tasks', (select count(*) from ct),
      'crm_tasks_late', (select count(*) from ct where due_at < now()),
      'crm_tasks_today', (select count(*) from ct where due_at >= now() and to_char(due_at at time zone 'Africa/Cairo', 'YYYY-MM-DD') = v_today),
      'quotes_open', (select count(*) from q where st in ('draft','sent')),
      'quotes_value', (select coalesce(sum(total), 0) from q where st in ('draft','sent')),
      'quotes_sent', (select count(*) from q where st = 'sent'), 'quotes_draft', (select count(*) from q where st = 'draft'),
      'accepted_no_sale', (select count(*) from q where st = 'accepted' and not exists (select 1 from public.sys_sales_orders x where x.quotation_id = q.id)),
      'discount_pending', case when v_sales >= 3 and v_who is null
                               then (select count(*) from public.sys_l_quotations x where x.discount_status::text = 'pending' and x.status::text = 'draft') else null end,
      'sales', (select count(*) from o), 'sales_total', (select coalesce(sum(total), 0) from o), 'paid', (select coalesce(sum(paid), 0) from o),
      'due', (select coalesce(sum(total - paid), 0) from o), 'due_count', (select count(*) from o where total > paid),
      'month_sales', (select coalesce(sum(total), 0) from o where to_char(o.created_at at time zone 'Africa/Cairo', 'YYYY-MM') = v_month),
      'month_collected', (select coalesce(sum(p.amount), 0) from public.sys_sales_payments p join o on o.id = p.order_id where to_char(p.paid_on, 'YYYY-MM') = v_month)
    ) into v_s;
  end if;

  if v_inst > 0 then
    select json_build_object(
      'pending', count(*) filter (where i.status::text = 'pending'), 'in_progress', count(*) filter (where i.status::text = 'in_progress'),
      'today', count(*) filter (where i.status::text <> 'cancelled' and i.scheduled_date::text = v_today),
      'late', count(*) filter (where i.status::text in ('pending','in_progress') and i.scheduled_date::text < v_today),
      'no_technician', count(*) filter (where i.status::text in ('pending','in_progress') and coalesce(btrim(i.technician::text), '') = ''))
      into v_i from public.sys_l_installations i
     where v_who is null or public.sys_crm_owner_email(i.technician::text) = v_who or lower(coalesce(i.created_by::text, '')) = v_who;
  end if;

  if array_length(v_pcos, 1) > 0 then
    select json_build_object(
      'not_received', count(*) filter (where p.received_at is null), 'due', coalesce(sum(p.total - p.paid), 0),
      'due_count', count(*) filter (where p.total > p.paid),
      'month_total', coalesce(sum(p.total) filter (where to_char(p.purchase_date, 'YYYY-MM') = v_month), 0))
      into v_p from public.sys_purchases p
     where p.status = 'open' and p.company = any(v_pcos) and (v_who is null or p.created_by = v_who);
  end if;

  if array_length(v_icos, 1) > 0 then
    with s as (
      select i.name, i.unit, i.min_qty, (select coalesce(sum(st.qty), 0) from public.sys_stock st where st.item_id = i.id) as qty
        from public.sys_items i where i.active and i.company = any(v_icos)
    )
    select json_build_object(
      'items', (select count(*) from s), 'qty', (select coalesce(sum(qty), 0) from s), 'zero', (select count(*) from s where qty = 0),
      'low', (select count(*) from s where min_qty is not null and qty <= min_qty),
      'low_list', coalesce((select json_agg(json_build_object('name', x.name, 'qty', x.qty, 'min_qty', x.min_qty, 'unit', x.unit))
                   from (select * from s where min_qty is not null and qty <= min_qty order by qty, name limit 6) x), '[]'::json),
      'counts_open', (select count(*) from public.sys_counts c where c.status = 'draft' and c.company = any(v_icos))) into v_st;
  end if;

  if array_length(v_tcos, 1) > 0 then
    select json_build_object(
      'open', count(*) filter (where t.assignee = v_eff and t.status in ('new','doing','blocked')),
      'late', count(*) filter (where t.assignee = v_eff and t.status in ('new','doing','blocked') and t.due_at < now()),
      'today', count(*) filter (where t.assignee = v_eff and t.status in ('new','doing','blocked') and t.due_at >= now()
                                and to_char(t.due_at at time zone 'Africa/Cairo', 'YYYY-MM-DD') = v_today),
      'blocked', count(*) filter (where t.assignee = v_eff and t.status = 'blocked'),
      'to_approve', count(*) filter (where t.assigned_by = v_eff and t.status = 'review'),
      'team_late', case when v_all then count(*) filter (where t.status in ('new','doing','blocked') and t.due_at < now()) else null end)
      into v_t from public.sys_tasks t where t.company = any(v_tcos);
  end if;

  if v_all then
    begin
      select count(*) into v_dec from public.sys_l_decisions d where d.status::text = 'pending';
    exception when others then v_dec := null;
    end;
  end if;
  if v_admin then
    select coalesce(json_agg(json_build_object('email', x.e, 'name', public.sys_name_of(x.e)) order by public.sys_name_of(x.e)), '[]'::json) into v_people
      from (select a.email as e from public.sys_admins a union select p.email from public.sys_permissions p) x;
  end if;

  return json_build_object('name', public.sys_name_of(v_me), 'is_admin', v_admin, 'today', v_today,
    'who', v_who, 'who_name', case when v_who is null then null else public.sys_name_of(v_who) end, 'people', v_people,
    'finance', public.sys_finance_can(),
    'sales', v_s, 'installs', v_i, 'purchases', v_p, 'stock', v_st, 'tasks', v_t, 'decisions', v_dec);
end;
$$;
revoke execute on function public.sys_dash(text) from public, anon;
grant execute on function public.sys_dash(text) to authenticated;

-- #####################################################################################
-- ## from AIX migration 124_sys_capture_fast.sql
-- #####################################################################################
-- ---------- small widenings on sys_ tables ----------
alter table public.sys_ai_jobs drop constraint if exists sys_ai_jobs_kind_check;
alter table public.sys_ai_jobs add constraint sys_ai_jobs_kind_check check (kind in ('invoice','voice','photo'));
alter table public.sys_balance_moves drop constraint if exists sys_balance_moves_source_check;
alter table public.sys_balance_moves add constraint sys_balance_moves_source_check check (source in ('manual','voice','photo'));
create index if not exists sys_audit_actor_at_idx on public.sys_audit (lower(actor), at desc);

-- same as 122, plus source 'photo'
create or replace function public.sys_balance_move_add(p_balance uuid, p_amount numeric, p_note text, p_source text default 'manual', p_ai_job uuid default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_me    text := public.sys_my_email();
  v_b     public.sys_balances;
  v_after numeric;
  v_note  text := btrim(coalesce(p_note, ''));
  v_src   text := case when p_source in ('voice','photo') then p_source else 'manual' end;
begin
  if not public.sys_finance_can() then raise exception 'not allowed'; end if;
  if p_amount is null or p_amount = 0 then raise exception 'amount required'; end if;
  if v_note = '' then raise exception 'note required'; end if;
  select * into v_b from public.sys_balances b where b.id = p_balance for update;
  if not found then raise exception 'account not found'; end if;
  v_after := coalesce(v_b.amount, 0) + p_amount;
  update public.sys_balances set amount = v_after, as_of = (now() at time zone 'Africa/Cairo')::date,
         source = case when p_amount > 0 then 'إيراد: ' else 'مصروف: ' end || left(v_note, 80), updated_by = v_me, updated_at = now()
   where id = p_balance;
  insert into public.sys_balance_moves (balance_id, amount, note, amount_after, source, ai_job, by_email)
  values (p_balance, p_amount, v_note, v_after, v_src,
          (select j.id from public.sys_ai_jobs j where j.id = p_ai_job and j.email = v_me), v_me);
  -- the history list of 119 keeps showing every change of the remaining amount
  insert into public.sys_balance_log (balance_id, account, amount, as_of, source, by_email)
  values (p_balance, v_b.account, v_after, (now() at time zone 'Africa/Cairo')::date,
          case when p_amount > 0 then '+' else '−' end || trim_scale(abs(p_amount))::text || ' ' || left(v_note, 80), v_me);
  return json_build_object('account', v_b.account, 'before', v_b.amount, 'amount', p_amount, 'after', v_after);
end;
$$;
revoke execute on function public.sys_balance_move_add(uuid, numeric, text, text, uuid) from public, anon;
grant execute on function public.sys_balance_move_add(uuid, numeric, text, text, uuid) to authenticated;

-- ---------- notes ----------
create table if not exists public.sys_notes (
  id         uuid primary key default gen_random_uuid(),
  email      text not null,
  title      text,
  body       text not null check (btrim(body) <> '' and length(body) <= 8000),
  image      text check (image is null or (image like 'data:image/%' and length(image) <= 2000000)),
  ai_job     uuid references public.sys_ai_jobs(id),
  created_at timestamptz not null default now()
);
create index if not exists sys_notes_email_idx on public.sys_notes (email, created_at desc);
alter table public.sys_notes enable row level security;
revoke all on public.sys_notes from anon, authenticated;

-- ---------- what may I capture into ----------
create or replace function public.sys_ai_target_ok(p_target text)
returns boolean language plpgsql stable security definer set search_path = '' as $$
declare v_any boolean;
begin
  select exists (select 1 from public.sys_companies c where c.active and (public.sys_is_admin()
           or exists (select 1 from public.sys_permissions p where p.company = c.id and p.email = public.sys_my_email()))) into v_any;
  return case p_target
    when 'purchase' then exists (select 1 from public.sys_companies c where c.active and public.sys_can(c.id, 'purchasing', 'edit'))
    when 'money'    then public.sys_finance_can()
    when 'client'   then public.sys_crm_level() >= 2
    when 'stock'    then exists (select 1 from public.sys_companies c where c.active and public.sys_can(c.id, 'inventory', 'edit'))
    when 'install'  then public.sys_lvl('tuya-suez', 'installs') >= 2
    when 'task'     then exists (select 1 from public.sys_companies c where c.active and public.sys_can(c.id, 'tasks', 'view'))
    when 'note'     then v_any
    else false end;
end;
$$;
revoke execute on function public.sys_ai_target_ok(text) from public, anon, authenticated;

create or replace function public.sys_ai_targets()
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if public.sys_my_email() = '' then raise exception 'not signed in'; end if;
  return json_build_object('targets', coalesce((select json_agg(t order by o) from unnest(array['purchase','money','client','stock','install','task','note'])
            with ordinality as x(t, o) where public.sys_ai_target_ok(t)), '[]'::json),
    'ready', public.sys_ai_cfg('gemini_api_key', null) is not null and to_regproc('net.http_post') is not null);
end;
$$;
revoke execute on function public.sys_ai_targets() from public, anon;
grant execute on function public.sys_ai_targets() to authenticated;

-- the instruction: one JSON shape for everything — {type, is_match, mismatch, transcript, data}
create or replace function public.sys_ai_prompt2(p_mode text, p_target text, p_allowed text[], p_ctx jsonb)
returns text language plpgsql stable security definer set search_path = '' as $$
declare
  v_schemas jsonb := jsonb_build_object(
    'purchase', '{"supplier": string|null, "date": "YYYY-MM-DD"|null, "invoice_ref": string|null, "items": [{"name": string, "qty": number, "unit_price": number|null}], "shipping": number|null, "total": number|null, "paid": number|null}',
    'money',    '{"direction": "in"|"out", "amount": number|null, "note": string, "date": "YYYY-MM-DD"|null, "account": string|null}',
    'client',   '{"name": string|null, "phone": string|null, "area": string|null, "note": string|null, "next_date": "YYYY-MM-DD"|null}',
    'stock',    '{"direction": "in"|"out", "items": [{"name": string, "qty": number}], "note": string|null}',
    'install',  '{"kind": "document"|"site_photo", "customer_name": string|null, "phone": string|null, "area": string|null, "address": string|null, "date": "YYYY-MM-DD"|null, "time": "HH:MM"|null, "technician": string|null, "notes": string|null}',
    'task',     '{"title": string, "details": string|null, "assignee": string|null, "due_date": "YYYY-MM-DD"|null, "due_time": "HH:MM"|null}',
    'note',     '{"title": string|null, "text": string}');
  v_what jsonb := jsonb_build_object(
    'purchase', 'a purchase from a supplier: an invoice, receipt, price list or delivery note of goods we bought (prices in Egyptian pounds unless another currency is written)',
    'money',    'money in or out of one of our accounts: a payment receipt, bank / InstaPay / wallet transfer screenshot, or an expense bill. «دخل، إيراد، استلمت، حصّلت» = in; «صرفت، دفعت، مصروف، خرج» = out',
    'client',   'a client: a business card, a WhatsApp chat or contact screenshot, a client''s request, or news about a client (call, visit, what they want)',
    'stock',    'goods coming into or going out of our warehouse: a delivery note, a stock list, a photo of boxes with labels and counts',
    'install',  'an installation job: either a document (order, address, appointment, WhatsApp message) or a photo of a site / devices being installed (then kind = site_photo)',
    'task',     'a job someone has to do: a handwritten note, a message, a list of to-dos',
    'note',     'anything worth keeping as a note: write a short title and the useful text in Arabic');
  v_t text;
  v_list text := '';
begin
  if p_target = 'auto' then
    foreach v_t in array p_allowed loop
      v_list := v_list || E'\n  "' || v_t || '" = ' || (v_what ->> v_t) || E'\n     data: ' || (v_schemas ->> v_t);
    end loop;
  else
    v_list := E'\n  "' || p_target || '" = ' || (v_what ->> p_target) || E'\n     data: ' || (v_schemas ->> p_target);
  end if;
  return 'You help Tuya Suez, a smart-home company in Egypt, enter data into its system from '
    || case p_mode when 'voice' then 'a short voice note in Egyptian Arabic' else 'photos / PDF pages' end || '.'
    || E'\nToday is ' || to_char(now() at time zone 'Africa/Cairo', 'YYYY-MM-DD (Day)') || ', Cairo time.'
    || case when p_target = 'auto' then E'\nDecide which ONE of these it is:' else E'\nThe user says it is:' end || v_list
    || case when p_target <> 'auto' then E'\nIf it is clearly NOT that, set "is_match": false and say why in "mismatch" (short, Egyptian Arabic) — still fill what you can.' else '' end
    || coalesce(E'\nOur accounts (use one of these names exactly when it is clear): ' || (p_ctx ->> 'accounts'), '')
    || coalesce(E'\nTeam members (use one of these names exactly): ' || (p_ctx ->> 'people'), '')
    || case when p_mode = 'voice' then E'\nTranscribe the voice note word for word in Arabic into "transcript".' else E'\n"transcript" = the main text you read, short (max 400 characters).' end
    || E'\nReturn ONLY one JSON object, no markdown:'
    || E'\n{"type": ' || case when p_target = 'auto' then '"' || array_to_string(p_allowed, '"|"') || '"|"unknown"' else '"' || p_target || '"' end
    || ', "is_match": true|false, "mismatch": string|null, "transcript": string|null, "data": {...the data shape of that type...}}'
    || E'\nNumbers are plain numbers («ألفين ونص» = 2500, no commas, no currency). Copy names as written. Never invent: use null.';
end;
$$;
revoke execute on function public.sys_ai_prompt2(text, text, text[], jsonb) from public, anon, authenticated;

-- p_mode: photo | voice. p_target: purchase|money|client|stock|install|task|note, or auto (voice only).
-- p_files: [{"mime": "image/jpeg"|"image/png"|"image/webp"|"application/pdf"|"audio/...", "data": base64}] — photo: 1..6, voice: 1.
create or replace function public.sys_ai_capture(p_mode text, p_target text, p_files jsonb)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me     text := public.sys_my_email();
  v_key    text := public.sys_ai_cfg('gemini_api_key', null);
  v_model  text := public.sys_ai_cfg('gemini_model', 'gemini-3.8-flash');
  v_lim_u  int  := public.sys_ai_cfg('ai_daily_limit_user', '40')::int;
  v_lim_t  int  := public.sys_ai_cfg('ai_daily_limit_total', '400')::int;
  v_day    timestamptz := ((now() at time zone 'Africa/Cairo')::date)::timestamp at time zone 'Africa/Cairo';
  v_used   int;
  v_all    int;
  v_allow  text[];
  v_ctx    jsonb := '{}'::jsonb;
  v_parts  jsonb := '[]'::jsonb;
  f        jsonb;
  v_n      int := 0;
  v_bytes  int := 0;
  v_mime   text;
  v_body   jsonb;
  v_req    bigint;
  v_id     uuid;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  if p_mode is null or p_mode not in ('photo','voice') then raise exception 'bad kind'; end if;
  select coalesce(array_agg(t order by o), '{}') into v_allow
    from unnest(array['purchase','money','client','stock','install','task','note']) with ordinality as x(t, o) where public.sys_ai_target_ok(t);
  if p_target = 'auto' then
    if p_mode <> 'voice' then raise exception 'choose a target'; end if;
    if cardinality(v_allow) = 0 then raise exception 'not allowed'; end if;
  elsif p_target is null or not (p_target = any(v_allow)) then raise exception 'not allowed';
  end if;
  if jsonb_typeof(coalesce(p_files, 'null'::jsonb)) <> 'array' then raise exception 'empty file'; end if;
  for f in select value from jsonb_array_elements(p_files) loop
    v_mime := f ->> 'mime'; v_n := v_n + 1; v_bytes := v_bytes + coalesce(length(f ->> 'data'), 0);
    if p_mode = 'photo' and coalesce(v_mime, '') not in ('image/jpeg','image/png','image/webp','application/pdf') then raise exception 'bad file type'; end if;
    if p_mode = 'voice' and coalesce(v_mime, '') not in ('audio/wav','audio/webm','audio/ogg','audio/mp3','audio/mpeg','audio/aac','audio/m4a','audio/flac') then raise exception 'bad file type'; end if;
    if coalesce(length(f ->> 'data'), 0) < 100 then raise exception 'empty file'; end if;
    if (f ->> 'data') !~ '^[A-Za-z0-9+/=\s]+$' then raise exception 'bad file'; end if;
    v_parts := v_parts || jsonb_build_array(jsonb_build_object('inline_data', jsonb_build_object('mime_type', v_mime, 'data', regexp_replace(f ->> 'data', '\s', '', 'g'))));
  end loop;
  if v_n = 0 then raise exception 'empty file'; end if;
  if (p_mode = 'photo' and v_n > 6) or (p_mode = 'voice' and v_n > 1) then raise exception 'too many files'; end if;
  if v_bytes > 9000000 then raise exception 'file too big'; end if;
  if v_key is null then raise exception 'ai not configured'; end if;
  if to_regproc('net.http_post') is null then raise exception 'ai not available'; end if;
  perform pg_advisory_xact_lock(hashtext('sys_ai_start'));
  select count(*) filter (where j.email = v_me), count(*) into v_used, v_all from public.sys_ai_jobs j where j.created_at >= v_day;
  if v_used >= v_lim_u then raise exception 'daily limit reached: %', v_lim_u; end if;
  if v_all >= v_lim_t then raise exception 'company daily limit reached: %', v_lim_t; end if;

  if public.sys_finance_can() and (p_target in ('money','auto')) then
    v_ctx := v_ctx || jsonb_build_object('accounts', (select string_agg('«' || b.account || '»', '، ' order by b.sort_order) from public.sys_balances b));
  end if;
  if p_target in ('task','install','auto') then
    v_ctx := v_ctx || jsonb_build_object('people', (select string_agg(distinct '«' || public.sys_name_of(x.e) || '»', '، ')
                        from (select a.email as e from public.sys_admins a union select p.email from public.sys_permissions p) x));
  end if;
  v_body := jsonb_build_object(
    'contents', jsonb_build_array(jsonb_build_object('role', 'user', 'parts',
        jsonb_build_array(jsonb_build_object('text', public.sys_ai_prompt2(p_mode, p_target, v_allow, v_ctx))) || v_parts)),
    'generationConfig', jsonb_build_object('responseMimeType', 'application/json', 'temperature', 0.1));
  begin
    execute 'select net.http_post(url := $1, body := $2, headers := $3, timeout_milliseconds := 90000)' into v_req
      using 'https://generativelanguage.googleapis.com/v1beta/models/' || v_model || ':generateContent', v_body,
            jsonb_build_object('Content-Type', 'application/json', 'x-goog-api-key', v_key);
  exception when undefined_function then
    execute 'select net.http_post(url := $1, body := $2, headers := $3)' into v_req
      using 'https://generativelanguage.googleapis.com/v1beta/models/' || v_model || ':generateContent', v_body,
            jsonb_build_object('Content-Type', 'application/json', 'x-goog-api-key', v_key);
  end;
  insert into public.sys_ai_jobs (email, kind, hint, model, request_id, bytes) values (v_me, p_mode, p_target, v_model, v_req, v_bytes)
  returning id into v_id;
  return json_build_object('job', v_id, 'left_today', v_lim_u - v_used - 1);
end;
$$;
revoke execute on function public.sys_ai_capture(text, text, jsonb) from public, anon;
grant execute on function public.sys_ai_capture(text, text, jsonb) to authenticated;

-- ---------- notes ----------
create or replace function public.sys_note_save(p_title text, p_body text, p_image text default null, p_ai_job uuid default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare v_id uuid;
begin
  if not public.sys_ai_target_ok('note') then raise exception 'not allowed'; end if;
  if length(btrim(coalesce(p_body, ''))) = 0 then raise exception 'note required'; end if;
  if p_image is not null and (p_image not like 'data:image/%' or length(p_image) > 2000000) then raise exception 'bad file'; end if;
  insert into public.sys_notes (email, title, body, image, ai_job)
  values (public.sys_my_email(), nullif(btrim(coalesce(p_title, '')), ''), btrim(p_body), p_image,
          (select j.id from public.sys_ai_jobs j where j.id = p_ai_job and j.email = public.sys_my_email()))
  returning id into v_id;
  perform public.sys_log('note.save', null, v_id::text, jsonb_build_object('summary', 'ملحوظة: ' || left(coalesce(nullif(btrim(coalesce(p_title, '')), ''), btrim(p_body)), 80)));
  return v_id;
end;
$$;
revoke execute on function public.sys_note_save(text, text, text, uuid) from public, anon;
grant execute on function public.sys_note_save(text, text, text, uuid) to authenticated;

create or replace function public.sys_notes_list(p_all boolean default false)
returns json language plpgsql stable security definer set search_path = '' as $$
declare v_me text := public.sys_my_email(); v_admin boolean := public.sys_is_admin();
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  return coalesce((select json_agg(json_build_object('id', n.id, 'title', n.title, 'body', n.body, 'image', n.image, 'at', n.created_at,
             'by', n.email, 'by_name', public.sys_name_of(n.email), 'mine', n.email = v_me) order by n.created_at desc)
      from (select * from public.sys_notes n where n.email = v_me or (v_admin and coalesce(p_all, false)) order by n.created_at desc limit 200) n), '[]'::json);
end;
$$;
revoke execute on function public.sys_notes_list(boolean) from public, anon;
grant execute on function public.sys_notes_list(boolean) to authenticated;

-- ---------- speed: team activity in one pass ----------
-- Same output as 121. Before: every source was read twice per person (counts + last 5). Now: one read of every source
-- for everybody, the owner resolved once per row, then grouped.
create or replace function public.sys_team_activity(p_range text default 'today')
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_since timestamptz := public.sys_range_start(p_range);
  v_from  timestamptz := least(public.sys_range_start(p_range), now() - interval '60 days');
begin
  if not public.sys_is_admin() then raise exception 'not allowed'; end if;
  return (
    with ppl as (
      select distinct x.e from (select a.email as e from public.sys_admins a
              union select pm.email from public.sys_permissions pm
              union select lower(btrim(t.email::text)) from public.sys_l_team_members t where coalesce(btrim(t.email::text), '') like '%@%') x
    ), ev as (
      select lower(a.actor) as e, a.at,
             case when a.action = 'task.status' and a.details ->> 'to' in ('done','review') then 'task_done'
                  when a.action like 'sale.%' or a.action like 'crm.%' then 'sales' else split_part(a.action, '.', 1) end as kind,
             case when a.action like 'task.%' then coalesce(a.details ->> 'summary', a.action) || ' — «' || coalesce(a.details ->> 'title', '') || '»'
                  else coalesce(a.details ->> 'summary', a.action) end as summary,
             case when a.action like 'task.%' then 'task/' || a.target when a.action like 'crm.lead.%' then 'lead/' || a.target
                  when a.action like 'crm.quote.%' then 'quote/' || a.target when a.action like 'sale.%' then 'sale/' || a.target
                  when a.action like 'purchase.%' then 'purchase/' || a.target when a.action like 'inst.%' then 'install/' || a.target end as route
        from public.sys_audit a
       where a.at >= v_from and a.actor is not null
         and a.action not in ('crm.followup','crm.lead.create','crm.quote.create','crm.quote.lines_replaced','crm.interaction','legacy.import')
         and a.action not like 'stock.%' and a.action not like 'crm.task.%'
      union all
      select public.sys_crm_owner_email(u.done_by::text), u.created_at, 'followup',
             'متابعة على «' || coalesce(l.name::text, '') || '»: ' || left(coalesce(u.note::text, ''), 90), 'lead/' || u.lead_id::text
        from public.sys_l_follow_ups u left join public.sys_l_leads l on l.id::text = u.lead_id::text where u.created_at >= v_from
      union all
      select public.sys_crm_owner_email(i.done_by::text), i.created_at, 'followup',
             case i.channel::text when 'call' then 'مكالمة' when 'whatsapp' then 'واتساب' when 'visit' then 'زيارة' when 'email' then 'إيميل' else 'تواصل' end
               || ' مع «' || coalesce(l.name::text, '') || '»'
               || coalesce(' — ' || case i.outcome::text when 'interested' then 'مهتم' when 'wants_visit' then 'عايز معاينة' when 'thinking' then 'بيفكر'
                    when 'not_interested' then 'مش مهتم' when 'not_now' then 'مش دلوقتي' when 'no_answer' then 'مردش' end, ''),
             'lead/' || i.lead_id::text
        from public.sys_l_interactions i left join public.sys_l_leads l on l.id::text = i.lead_id::text where i.created_at >= v_from
      union all
      select public.sys_crm_owner_email(l.created_by::text), l.created_at, 'lead', 'عميل جديد «' || l.name::text || '»', 'lead/' || l.id::text
        from public.sys_l_leads l where l.created_at >= v_from
      union all
      select lower(btrim(coalesce(q.created_by::text, ''))), q.created_at, 'quote',
             'عرض سعر ' || coalesce(q.quote_number::text, '') || ' لـ «' || coalesce(q.client_name::text, '') || '» — ' || coalesce(trim_scale(q.total::numeric)::text, '0') || ' ج',
             'quote/' || q.id::text
        from public.sys_l_quotations q where q.created_at >= v_from
      union all
      select lower(m.by_email), m.at, 'move',
             case m.kind when 'in' then 'وارد ' when 'out' then 'صادر ' when 'adjust' then 'تسوية جرد ' else 'تحويل ' end
               || trim_scale(abs(m.qty))::text || ' «' || coalesce(i.name, '') || '»'
               || coalesce(' — ' || case split_part(m.ref, ':', 1) when 'purchase' then 'شراء ' || split_part(m.ref, ':', 2)
                    when 'sale' then 'بيعة ' || split_part(m.ref, ':', 2) when 'install' then 'تركيب' when 'count' then 'جرد' end, ''), null
        from public.sys_moves m join public.sys_items i on i.id = m.item_id
       where m.at >= v_from and coalesce(m.ref, '') not in ('STOCK30-11-2026','legacy-import') and m.kind <> 'transfer_in'
      union all
      select public.sys_crm_owner_email(t.done_by::text), t.done_at, 'task_done', 'قفل مهمة عميل «' || coalesce(t.title::text, '') || '»',
             case when t.lead_id is null then null else 'lead/' || t.lead_id::text end
        from public.sys_l_tasks t where t.status::text <> 'open' and t.done_at >= v_from
    ), mine as (
      select ev.* from ev join ppl on ppl.e = ev.e
    ), agg as (
      select p.e, public.sys_name_of(p.e) as name,
             count(m.e) filter (where m.at >= v_since) as total,
             json_build_object('followup', count(m.e) filter (where m.at >= v_since and m.kind = 'followup'),
                               'lead', count(m.e) filter (where m.at >= v_since and m.kind = 'lead'),
                               'quote', count(m.e) filter (where m.at >= v_since and m.kind = 'quote'),
                               'task_done', count(m.e) filter (where m.at >= v_since and m.kind = 'task_done'),
                               'move', count(m.e) filter (where m.at >= v_since and m.kind = 'move'),
                               'total', count(m.e) filter (where m.at >= v_since)) as counts,
             max(m.at) as last_at
        from ppl p left join mine m on m.e = p.e group by p.e
    )
    select json_build_object('range', coalesce(p_range, 'today'), 'since', v_since, 'people', coalesce(json_agg(json_build_object(
             'email', a.e, 'name', a.name, 'counts', a.counts, 'total', a.total, 'last_at', a.last_at,
             'last', coalesce((select json_agg(json_build_object('at', z.at, 'kind', z.kind, 'summary', z.summary, 'route', z.route) order by z.at desc)
                                 from (select * from mine m2 where m2.e = a.e order by m2.at desc limit 5) z), '[]'::json))
           order by a.total desc, a.last_at desc nulls last, a.name), '[]'::json))
      from agg a);
end;
$$;
revoke execute on function public.sys_team_activity(text) from public, anon;
grant execute on function public.sys_team_activity(text) to authenticated;

-- #####################################################################################
-- ## from AIX migration 125_sys_imports.sql
-- #####################################################################################
-- =====================================================================================
-- 1) tables
-- =====================================================================================
alter table public.sys_items add column if not exists unit_cost numeric check (unit_cost is null or unit_cost >= 0);

create sequence if not exists public.sys_import_no_seq;
create table if not exists public.sys_imports (
  id               uuid primary key default gen_random_uuid(),
  company          text not null default 'tuya-suez' references public.sys_companies(id),
  number           text not null unique,
  ref              text unique,                                   -- رقم الفاتورة / المرجع (اختياري)
  supplier_name    text,                                          -- null = مش موجود
  currency         text not null default 'RMB' check (currency ~ '^[A-Z]{3}$'),
  order_date       date not null default (now() at time zone 'Africa/Cairo')::date,
  stage            text not null default 'ordered' check (stage in ('ordered','partly_paid','shipped','customs','arrived','received','cancelled')),
  supplier_shipping numeric not null default 0 check (supplier_shipping >= 0),   -- بالعملة
  egypt_shipping   numeric not null default 0 check (egypt_shipping >= 0),       -- بالمصري
  customs          numeric not null default 0 check (customs >= 0),              -- بالمصري
  other_costs      numeric not null default 0 check (other_costs >= 0),          -- بالمصري
  notes            text,
  warehouse_id     uuid references public.sys_warehouses(id),
  received_at      timestamptz,
  received_by      text,
  created_by       text,
  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now()
);
create table if not exists public.sys_import_lines (
  id          uuid primary key default gen_random_uuid(),
  import_id   uuid not null references public.sys_imports(id) on delete cascade,
  item_id     uuid references public.sys_items(id),
  name        text not null check (btrim(name) <> ''),
  qty         numeric not null check (qty > 0),
  unit_price  numeric not null default 0 check (unit_price >= 0),   -- بالعملة
  sort_order  int not null default 0
);
create index if not exists sys_import_lines_import_idx on public.sys_import_lines (import_id);
create table if not exists public.sys_import_payments (
  id          uuid primary key default gen_random_uuid(),
  import_id   uuid not null references public.sys_imports(id),
  amount_fx   numeric not null check (amount_fx <> 0),            -- بالعملة (سالب = تصحيح)
  amount_egp  numeric check (amount_egp is null or amount_egp >= 0),  -- اللي اتدفع فعلاً بالمصري (null = مش موجود)
  paid_on     date not null default (now() at time zone 'Africa/Cairo')::date,
  note        text,
  by_email    text,
  created_at  timestamptz not null default now()
);
create index if not exists sys_import_payments_import_idx on public.sys_import_payments (import_id);
alter table public.sys_imports         enable row level security;
alter table public.sys_import_lines    enable row level security;
alter table public.sys_import_payments enable row level security;
revoke all on public.sys_imports, public.sys_import_lines, public.sys_import_payments from anon, authenticated;
revoke all on sequence public.sys_import_no_seq from anon, authenticated;

create or replace function public.sys_import_can()
returns boolean language sql stable security definer set search_path = '' as $$
  select public.sys_is_admin() or public.sys_finance_can();
$$;
revoke execute on function public.sys_import_can() from public, anon, authenticated;

-- =====================================================================================
-- 2) the numbers of one import (shared by the list, the screen, the money card and the receive)
-- =====================================================================================
create or replace function public.sys_import_calc(p_id uuid)
returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare
  v_i     public.sys_imports;
  v_goods numeric; v_total numeric; v_paid numeric; v_fx_known numeric; v_egp_known numeric; v_rate numeric; v_landed numeric;
begin
  select * into v_i from public.sys_imports i where i.id = p_id;
  if not found then return null; end if;
  select coalesce(sum(l.qty * l.unit_price), 0) into v_goods from public.sys_import_lines l where l.import_id = p_id;
  v_total := v_goods + v_i.supplier_shipping;
  select coalesce(sum(p.amount_fx), 0), coalesce(sum(p.amount_fx) filter (where p.amount_egp is not null), 0),
         coalesce(sum(p.amount_egp) filter (where p.amount_egp is not null), 0)
    into v_paid, v_fx_known, v_egp_known from public.sys_import_payments p where p.import_id = p_id;
  v_rate := case when v_fx_known > 0 then round(v_egp_known / v_fx_known, 4) end;
  v_landed := case when v_rate is not null then round(v_total * v_rate + v_i.egypt_shipping + v_i.customs + v_i.other_costs, 2) end;
  return jsonb_build_object('goods_fx', v_goods, 'total_fx', v_total, 'paid_fx', v_paid, 'due_fx', v_total - v_paid,
    'paid_egp', v_egp_known, 'rate', v_rate, 'egypt_costs', v_i.egypt_shipping + v_i.customs + v_i.other_costs,
    'landed_egp', v_landed, 'due_egp', case when v_rate is not null then round((v_total - v_paid) * v_rate, 2) end,
    'total_egp', case when v_rate is not null then round(v_total * v_rate, 2) end);
end;
$$;
revoke execute on function public.sys_import_calc(uuid) from public, anon, authenticated;

create or replace function public.sys_imports_list(p_filter text default null)
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_import_can() then raise exception 'not allowed'; end if;
  return coalesce((select json_agg(x.j order by x.d desc, x.c desc) from (
    select i.order_date as d, i.created_at as c, to_jsonb(i) - 'created_by' || public.sys_import_calc(i.id)
             || jsonb_build_object('lines', (select count(*) from public.sys_import_lines l where l.import_id = i.id)) as j
      from public.sys_imports i
     where case coalesce(nullif(p_filter, ''), 'open') when 'all' then true when 'received' then i.stage = 'received'
             when 'cancelled' then i.stage = 'cancelled' else i.stage not in ('received','cancelled') end) x), '[]'::json);
end;
$$;
revoke execute on function public.sys_imports_list(text) from public, anon;
grant execute on function public.sys_imports_list(text) to authenticated;

create or replace function public.sys_import_get(p_id uuid)
returns json language plpgsql stable security definer set search_path = '' as $$
declare v_i public.sys_imports; v_c jsonb;
begin
  if not public.sys_import_can() then raise exception 'not allowed'; end if;
  select * into v_i from public.sys_imports i where i.id = p_id;
  if not found then raise exception 'import not found'; end if;
  v_c := public.sys_import_calc(p_id);
  return json_build_object('import', to_jsonb(v_i) || v_c || jsonb_build_object('created_by_name', public.sys_name_of(v_i.created_by),
             'warehouse_name', (select w.name from public.sys_warehouses w where w.id = v_i.warehouse_id)),
    'lines', coalesce((select json_agg(json_build_object('id', l.id, 'item_id', l.item_id, 'item_name', it.name, 'name', l.name, 'qty', l.qty,
               'unit_price', l.unit_price, 'line_fx', l.qty * l.unit_price,
               -- landed cost of one piece: this line's share of the goods value × (everything paid to bring it, in EGP) / qty
               'landed_unit_egp', case when (v_c ->> 'landed_egp') is not null and (v_c ->> 'goods_fx')::numeric > 0
                 then round(l.qty * l.unit_price / (v_c ->> 'goods_fx')::numeric * (v_c ->> 'landed_egp')::numeric / l.qty, 2) end) order by l.sort_order)
             from public.sys_import_lines l left join public.sys_items it on it.id = l.item_id where l.import_id = p_id), '[]'::json),
    'payments', coalesce((select json_agg(json_build_object('id', p.id, 'amount_fx', p.amount_fx, 'amount_egp', p.amount_egp,
               'rate', case when p.amount_egp is not null and p.amount_fx > 0 then round(p.amount_egp / p.amount_fx, 4) end,
               'paid_on', p.paid_on, 'note', p.note, 'by_name', public.sys_name_of(p.by_email)) order by p.paid_on, p.created_at)
             from public.sys_import_payments p where p.import_id = p_id), '[]'::json),
    'items', coalesce((select json_agg(json_build_object('id', it.id, 'name', it.name) order by it.name)
             from public.sys_items it where it.company = v_i.company and it.active), '[]'::json));
end;
$$;
revoke execute on function public.sys_import_get(uuid) from public, anon;
grant execute on function public.sys_import_get(uuid) to authenticated;

-- add (p_id null) or edit. p_head: supplier_name, currency, order_date, ref, supplier_shipping, egypt_shipping, customs, other_costs, notes
-- p_lines: [{name, qty, unit_price, item_id|null}] — after «اتستلم» the lines are locked (the stock already moved).
create or replace function public.sys_import_save(p_id uuid, p_head jsonb, p_lines jsonb)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_h   jsonb := coalesce(p_head, '{}'::jsonb);
  v_old public.sys_imports;
  v_id  uuid;
  v_num text;
  it    jsonb;
  n     int := 0;
  v_item uuid;
  num   text;
begin
  if not public.sys_import_can() then raise exception 'not allowed'; end if;
  foreach num in array array['supplier_shipping','egypt_shipping','customs','other_costs'] loop
    if coalesce(nullif(v_h ->> num, '')::numeric, 0) < 0 then raise exception 'amount must be zero or more'; end if;
  end loop;
  if p_id is not null then
    select * into v_old from public.sys_imports i where i.id = p_id for update;
    if not found then raise exception 'import not found'; end if;
    if v_old.stage = 'cancelled' then raise exception 'import is cancelled'; end if;
  end if;
  -- the lines are checked before a number is taken (a refused save leaves no gap in the numbers)
  if p_id is null or p_lines is not null then
    if jsonb_typeof(coalesce(p_lines, 'null'::jsonb)) <> 'array'
       or not exists (select 1 from jsonb_array_elements(p_lines) x where coalesce(btrim(x ->> 'name'), '') <> '') then
      if p_id is null or v_old.received_at is null then raise exception 'add at least one line'; end if;
    end if;
  end if;
  if p_id is null then
    v_num := 'IM-' || to_char(nextval('public.sys_import_no_seq'), 'FM0000');
    insert into public.sys_imports (number, ref, supplier_name, currency, order_date, supplier_shipping, egypt_shipping, customs, other_costs, notes, created_by)
    values (v_num, nullif(btrim(coalesce(v_h ->> 'ref', '')), ''), nullif(btrim(coalesce(v_h ->> 'supplier_name', '')), ''),
            upper(coalesce(nullif(btrim(coalesce(v_h ->> 'currency', '')), ''), 'RMB')),
            coalesce(nullif(v_h ->> 'order_date', '')::date, (now() at time zone 'Africa/Cairo')::date),
            coalesce(nullif(v_h ->> 'supplier_shipping', '')::numeric, 0), coalesce(nullif(v_h ->> 'egypt_shipping', '')::numeric, 0),
            coalesce(nullif(v_h ->> 'customs', '')::numeric, 0), coalesce(nullif(v_h ->> 'other_costs', '')::numeric, 0),
            nullif(btrim(coalesce(v_h ->> 'notes', '')), ''), public.sys_my_email())
    returning id into v_id;
  else
    v_id := p_id; v_num := v_old.number;
    update public.sys_imports i set
      ref = case when v_h ? 'ref' then nullif(btrim(coalesce(v_h ->> 'ref', '')), '') else i.ref end,
      supplier_name = case when v_h ? 'supplier_name' then nullif(btrim(coalesce(v_h ->> 'supplier_name', '')), '') else i.supplier_name end,
      currency = case when v_h ? 'currency' and v_old.received_at is null then upper(coalesce(nullif(btrim(coalesce(v_h ->> 'currency', '')), ''), i.currency)) else i.currency end,
      order_date = coalesce(nullif(v_h ->> 'order_date', '')::date, i.order_date),
      supplier_shipping = case when v_h ? 'supplier_shipping' then coalesce(nullif(v_h ->> 'supplier_shipping', '')::numeric, 0) else i.supplier_shipping end,
      egypt_shipping = case when v_h ? 'egypt_shipping' then coalesce(nullif(v_h ->> 'egypt_shipping', '')::numeric, 0) else i.egypt_shipping end,
      customs = case when v_h ? 'customs' then coalesce(nullif(v_h ->> 'customs', '')::numeric, 0) else i.customs end,
      other_costs = case when v_h ? 'other_costs' then coalesce(nullif(v_h ->> 'other_costs', '')::numeric, 0) else i.other_costs end,
      notes = case when v_h ? 'notes' then nullif(btrim(coalesce(v_h ->> 'notes', '')), '') else i.notes end,
      updated_at = now()
     where i.id = p_id;
  end if;
  if p_lines is not null and (v_old.received_at is null) then
    if jsonb_typeof(p_lines) <> 'array' then raise exception 'add at least one line'; end if;
    delete from public.sys_import_lines l where l.import_id = v_id;
    for it in select value from jsonb_array_elements(p_lines) loop
      if coalesce(btrim(it ->> 'name'), '') = '' then continue; end if;
      if coalesce(nullif(it ->> 'qty', '')::numeric, 0) <= 0 then raise exception 'qty must be more than zero'; end if;
      if coalesce(nullif(it ->> 'unit_price', '')::numeric, 0) < 0 then raise exception 'price must be zero or more'; end if;
      v_item := nullif(it ->> 'item_id', '')::uuid;
      if v_item is not null and not exists (select 1 from public.sys_items s where s.id = v_item and s.company = 'tuya-suez') then raise exception 'item not found in this company'; end if;
      insert into public.sys_import_lines (import_id, item_id, name, qty, unit_price, sort_order)
      values (v_id, v_item, btrim(it ->> 'name'), (it ->> 'qty')::numeric, coalesce(nullif(it ->> 'unit_price', '')::numeric, 0), n);
      n := n + 1;
    end loop;
    if n = 0 then raise exception 'add at least one line'; end if;
  end if;
  perform public.sys_log(case when p_id is null then 'import.create' else 'import.update' end, 'tuya-suez', v_id::text, jsonb_build_object(
    'summary', case when p_id is null then 'استيراد جديد ' else 'تعديل استيراد ' end || v_num || coalesce(' من «' || nullif(btrim(coalesce(v_h ->> 'supplier_name', '')), '') || '»', '')));
  return json_build_object('id', v_id, 'number', v_num);
end;
$$;
revoke execute on function public.sys_import_save(uuid, jsonb, jsonb) from public, anon;
grant execute on function public.sys_import_save(uuid, jsonb, jsonb) to authenticated;

-- a payment: in the currency, plus what it really cost in EGP when known (that gives the real exchange rate)
create or replace function public.sys_import_pay(p_id uuid, p_amount_fx numeric, p_amount_egp numeric default null, p_date date default null, p_note text default null)
returns json language plpgsql security definer set search_path = '' as $$
declare v_i public.sys_imports; v_c jsonb;
begin
  if not public.sys_import_can() then raise exception 'not allowed'; end if;
  select * into v_i from public.sys_imports i where i.id = p_id for update;
  if not found then raise exception 'import not found'; end if;
  if v_i.stage = 'cancelled' then raise exception 'import is cancelled'; end if;
  if p_amount_fx is null or p_amount_fx = 0 then raise exception 'amount required'; end if;
  if p_amount_egp is not null and p_amount_egp < 0 then raise exception 'amount must be zero or more'; end if;
  v_c := public.sys_import_calc(p_id);
  if (v_c ->> 'paid_fx')::numeric + p_amount_fx > (v_c ->> 'total_fx')::numeric then raise exception 'more than what is left: %', trim_scale((v_c ->> 'due_fx')::numeric); end if;
  if (v_c ->> 'paid_fx')::numeric + p_amount_fx < 0 then raise exception 'paid is more than total'; end if;
  insert into public.sys_import_payments (import_id, amount_fx, amount_egp, paid_on, note, by_email)
  values (p_id, p_amount_fx, p_amount_egp, coalesce(p_date, (now() at time zone 'Africa/Cairo')::date), nullif(btrim(coalesce(p_note, '')), ''), public.sys_my_email());
  if v_i.stage = 'ordered' then update public.sys_imports set stage = 'partly_paid', updated_at = now() where id = p_id; end if;
  perform public.sys_log('import.pay', 'tuya-suez', p_id::text, jsonb_build_object('summary', 'دفعة ' || trim_scale(p_amount_fx)::text || ' ' || v_i.currency
    || coalesce(' (' || trim_scale(p_amount_egp)::text || ' ج)', '') || ' على ' || v_i.number));
  return public.sys_import_calc(p_id)::json;
end;
$$;
revoke execute on function public.sys_import_pay(uuid, numeric, numeric, date, text) from public, anon;
grant execute on function public.sys_import_pay(uuid, numeric, numeric, date, text) to authenticated;

create or replace function public.sys_import_stage(p_id uuid, p_stage text)
returns text language plpgsql security definer set search_path = '' as $$
declare v_i public.sys_imports;
begin
  if not public.sys_import_can() then raise exception 'not allowed'; end if;
  if p_stage is null or p_stage not in ('ordered','partly_paid','shipped','customs','arrived','cancelled') then raise exception 'bad stage'; end if;
  select * into v_i from public.sys_imports i where i.id = p_id for update;
  if not found then raise exception 'import not found'; end if;
  if v_i.stage = 'received' then raise exception 'already received'; end if;
  update public.sys_imports set stage = p_stage, updated_at = now() where id = p_id;
  perform public.sys_log('import.stage', 'tuya-suez', p_id::text, jsonb_build_object('summary', v_i.number || ': ' ||
    case p_stage when 'ordered' then 'اتطلب' when 'partly_paid' then 'اتدفع جزء' when 'shipped' then 'اتشحن' when 'customs' then 'في الجمارك'
                 when 'arrived' then 'وصل' else 'اتلغى' end, 'from', v_i.stage));
  return p_stage;
end;
$$;
revoke execute on function public.sys_import_stage(uuid, text) from public, anon;
grant execute on function public.sys_import_stage(uuid, text) to authenticated;

-- «استلام للمخزن»: once; unlinked lines become new stock items; unit cost = weighted average when the landed cost is known
create or replace function public.sys_import_receive(p_id uuid, p_warehouse uuid default null)
returns json language plpgsql security definer set search_path = '' as $$
declare
  v_i    public.sys_imports;
  v_wh   uuid;
  v_c    jsonb;
  r      record;
  v_item uuid;
  v_unit numeric;
  v_have numeric;
  v_n    int := 0;
begin
  if not public.sys_import_can() then raise exception 'not allowed'; end if;
  select * into v_i from public.sys_imports i where i.id = p_id for update;
  if not found then raise exception 'import not found'; end if;
  if v_i.stage = 'cancelled' then raise exception 'import is cancelled'; end if;
  if v_i.received_at is not null then raise exception 'already received'; end if;
  v_wh := public.sys_wh_pick(v_i.company, p_warehouse);
  v_c := public.sys_import_calc(p_id);
  for r in select l.* from public.sys_import_lines l where l.import_id = p_id order by l.sort_order loop
    v_item := r.item_id;
    if v_item is null then
      select s.id into v_item from public.sys_items s where s.company = v_i.company and s.active and lower(btrim(s.name)) = lower(btrim(r.name)) limit 1;
      if v_item is null then
        insert into public.sys_items (company, name, category) values (v_i.company, btrim(r.name), 'استيراد') returning id into v_item;
      end if;
      update public.sys_import_lines set item_id = v_item where id = r.id;
    end if;
    v_unit := case when (v_c ->> 'landed_egp') is not null and (v_c ->> 'goods_fx')::numeric > 0
                   then round(r.qty * r.unit_price / (v_c ->> 'goods_fx')::numeric * (v_c ->> 'landed_egp')::numeric / r.qty, 2) end;
    if v_unit is not null then
      select coalesce(sum(s.qty), 0) into v_have from public.sys_stock s where s.item_id = v_item;
      update public.sys_items s set unit_cost = case when s.unit_cost is null or v_have <= 0 then v_unit
                                                    else round((s.unit_cost * v_have + v_unit * r.qty) / (v_have + r.qty), 2) end
       where s.id = v_item;
    end if;
    perform public.sys_stock_move(v_i.company, v_item, v_wh, 'in', r.qty, 'import:' || v_i.number, 'استيراد ' || coalesce(v_i.supplier_name, ''), false);
    v_n := v_n + 1;
  end loop;
  if v_n = 0 then raise exception 'add at least one line'; end if;
  update public.sys_imports set stage = 'received', received_at = now(), received_by = public.sys_my_email(), warehouse_id = v_wh, updated_at = now() where id = p_id;
  perform public.sys_log('import.receive', v_i.company, p_id::text, jsonb_build_object('summary', 'استلام ' || v_i.number || ' في المخزن — ' || v_n || ' صنف'
    || case when (v_c ->> 'landed_egp') is null then ' (التكلفة الواصلة مش موجودة: سعر الصرف مش معروف)' else '' end));
  return json_build_object('items', v_n, 'warehouse_id', v_wh, 'costed', (v_c ->> 'landed_egp') is not null);
end;
$$;
revoke execute on function public.sys_import_receive(uuid, uuid) from public, anon;
grant execute on function public.sys_import_receive(uuid, uuid) to authenticated;

-- =====================================================================================
-- 3) item cost (allowed people only)
-- =====================================================================================
create or replace function public.sys_item_costs(p_company text default 'tuya-suez')
returns json language plpgsql stable security definer set search_path = '' as $$
begin
  if not public.sys_import_can() then raise exception 'not allowed'; end if;
  return coalesce((select json_object_agg(i.id, i.unit_cost) from public.sys_items i where i.company = p_company and i.active), '{}'::json);
end;
$$;
revoke execute on function public.sys_item_costs(text) from public, anon;
grant execute on function public.sys_item_costs(text) to authenticated;

create or replace function public.sys_item_cost_set(p_item uuid, p_cost numeric)
returns void language plpgsql security definer set search_path = '' as $$
declare v_old numeric; v_name text;
begin
  if not public.sys_import_can() then raise exception 'not allowed'; end if;
  if p_cost is not null and p_cost < 0 then raise exception 'price must be zero or more'; end if;
  select i.unit_cost, i.name into v_old, v_name from public.sys_items i where i.id = p_item for update;
  if v_name is null then raise exception 'item not found'; end if;
  update public.sys_items set unit_cost = p_cost, updated_at = now() where id = p_item;
  perform public.sys_log('item.cost', 'tuya-suez', p_item::text, jsonb_build_object('summary', 'تكلفة «' || v_name || '» اتعدّلت', 'before', v_old, 'after', p_cost));
end;
$$;
revoke execute on function public.sys_item_cost_set(uuid, numeric) from public, anon;
grant execute on function public.sys_item_cost_set(uuid, numeric) to authenticated;

-- fill unit_cost once from the old inventory (read only). Matching: same name; «(2)» ← «(2nd row)»; «ADDVISION indoor/outdoor» ← «ADDVISION»;
-- «LWF2 wifi» ← «LWF2». Names compared without case / extra spaces. Items that already have a cost are not touched.
do $$
declare v_n int := 0;
begin
  if not exists (select 1 from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'inventory_items' and c.column_name = 'unit_cost') then
    raise notice 'sys 125: public.sys_l_inventory_items.unit_cost not found — item costs stay empty';
    return;
  end if;
  execute $q$
    with old as (
      select lower(regexp_replace(btrim(ii.name::text), '\s+', ' ', 'g')) as k, max(ii.unit_cost::numeric) as cost
        from public.sys_l_inventory_items ii where ii.unit_cost is not null and ii.unit_cost::numeric >= 0 group by 1
    ), cand as (
      select s.id, lower(regexp_replace(btrim(s.name), '\s+', ' ', 'g')) as k from public.sys_items s where s.company = 'tuya-suez' and s.unit_cost is null
    ), keys as (
      select c.id, c.k as k1,
             replace(c.k, '(2)', '(2nd row)') as k2,
             btrim(regexp_replace(c.k, '\s+(indoor|outdoor)$', '')) as k3,
             btrim(regexp_replace(c.k, '\s+wifi$', '')) as k4
        from cand c
    )
    update public.sys_items s set unit_cost = m.cost
      from (select k.id, coalesce((select o.cost from old o where o.k = k.k1),
                                  (select o.cost from old o where o.k = k.k2 and k.k1 like '%(2)%'),
                                  (select o.cost from old o where o.k = k.k3 and k.k1 like '%addvision%'),
                                  (select o.cost from old o where o.k = k.k4 and k.k1 like '%lwf2%')) as cost
              from keys k) m
     where s.id = m.id and m.cost is not null
  $q$;
  get diagnostics v_n = row_count;
  raise notice 'sys 125: unit cost filled for % items from inventory_items', v_n;
end $$;

-- =====================================================================================
-- 4) the money card
-- =====================================================================================
create or replace function public.sys_money_overview()
returns json language plpgsql stable security definer set search_path = '' as $$
declare
  v_manual text := 'قيمة المخزون (بالتكلفة)';
  v_cash numeric; v_stock numeric; v_nocost int; v_items int;
  v_transit numeric := 0; v_due_imp numeric := 0; v_unknown jsonb := '[]'::jsonb; v_due_local numeric; c jsonb; r record;
begin
  if not public.sys_finance_can() then raise exception 'not allowed'; end if;
  select coalesce(sum(b.amount), 0) into v_cash from public.sys_balances b where b.account <> v_manual;
  select coalesce(sum(t.q * i.unit_cost) filter (where i.unit_cost is not null), 0), count(*) filter (where i.unit_cost is null and t.q > 0), count(*) filter (where t.q > 0)
    into v_stock, v_nocost, v_items
    from public.sys_items i cross join lateral (select coalesce(sum(s.qty), 0) as q from public.sys_stock s where s.item_id = i.id) t where i.active;
  for r in select i.id, i.number, i.currency from public.sys_imports i where i.stage not in ('received','cancelled') loop
    c := public.sys_import_calc(r.id);
    if (c ->> 'rate') is null then
      v_unknown := v_unknown || jsonb_build_array(jsonb_build_object('number', r.number, 'currency', r.currency, 'total_fx', c -> 'total_fx', 'due_fx', c -> 'due_fx', 'paid_fx', c -> 'paid_fx'));
    else
      v_transit := v_transit + (c ->> 'landed_egp')::numeric;
      v_due_imp := v_due_imp + (c ->> 'due_egp')::numeric;
    end if;
  end loop;
  select coalesce(sum(p.total - p.paid), 0) into v_due_local from public.sys_purchases p where p.status = 'open';
  return json_build_object(
    'cash', v_cash, 'stock_value', v_stock, 'stock_items', v_items, 'stock_items_no_cost', v_nocost,
    'transit_egp', v_transit, 'due_imports_egp', v_due_imp, 'due_local_egp', v_due_local, 'unknown_rate', v_unknown,
    'total', v_cash + v_stock + v_transit - v_due_imp - v_due_local,
    'manual_stock_row', (select b.amount from public.sys_balances b where b.account = v_manual));
end;
$$;
revoke execute on function public.sys_money_overview() from public, anon;
grant execute on function public.sys_money_overview() to authenticated;

-- «مين عمل إيه»: import.* and item.cost lines stay with the admins / finance viewers (the feed of 118 shows them to admins only)

-- (the Tuya Suez seed invoice of migration 125 is left out for Tuya Suez)

-- #####################################################################################
-- ## from AIX migration 126_sys_ai_speed.sql
-- #####################################################################################
create table if not exists public.sys_ai_sends (
  job_id    uuid primary key references public.sys_ai_jobs(id) on delete cascade,
  contents  jsonb not null,                    -- {"contents": [...]} بالظبط زي ما اتبعت — من غير المفتاح
  models    text[] not null,                   -- الموديلات اللي اتجربت بالترتيب
  thinking  boolean not null default true,     -- false بعد ما Gemini رفض الـ thinkingConfig
  attempt   int not null default 1,
  sent_at   timestamptz not null default now()
);
alter table public.sys_ai_sends enable row level security;
revoke all on public.sys_ai_sends from anon, authenticated;

-- the smallest thinking each model family accepts, JSON answer, capped length
create or replace function public.sys_ai_gen_config(p_model text, p_thinking boolean)
returns jsonb language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('responseMimeType', 'application/json', 'temperature', 0.1,
           'maxOutputTokens', coalesce(nullif(public.sys_ai_cfg('ai_max_tokens', '4096'), '')::int, 4096))
      || case when not p_thinking then '{}'::jsonb
              when p_model ~* '^gemini-3' then jsonb_build_object('thinkingConfig', jsonb_build_object('thinkingLevel', case when p_model ~* 'pro' then 'low' else 'minimal' end))
              else jsonb_build_object('thinkingConfig', jsonb_build_object('thinkingBudget', 0)) end;
$$;
revoke execute on function public.sys_ai_gen_config(text, boolean) from public, anon, authenticated;

-- one POST to Gemini through pg_net (30s). p_body = {"contents": [...]}; the key is read here and never stored with the body.
create or replace function public.sys_ai_post(p_model text, p_body jsonb, p_thinking boolean)
returns bigint language plpgsql volatile security definer set search_path = '' as $$
declare
  v_key  text := public.sys_ai_cfg('gemini_api_key', null);
  v_ms   int  := coalesce(nullif(public.sys_ai_cfg('ai_timeout_ms', '30000'), '')::int, 30000);
  v_url  text := 'https://generativelanguage.googleapis.com/v1beta/models/' || p_model || ':generateContent';
  v_body jsonb := p_body || jsonb_build_object('generationConfig', public.sys_ai_gen_config(p_model, p_thinking));
  v_hdr  jsonb;
  v_req  bigint;
begin
  if v_key is null then raise exception 'ai not configured'; end if;
  if p_model !~ '^[A-Za-z0-9._-]+$' then raise exception 'bad model name'; end if;
  v_hdr := jsonb_build_object('Content-Type', 'application/json', 'x-goog-api-key', v_key);
  begin
    execute 'select net.http_post(url := $1, body := $2, headers := $3, timeout_milliseconds := $4)' into v_req using v_url, v_body, v_hdr, v_ms;
  exception when undefined_function then   -- an older pg_net without the timeout argument
    execute 'select net.http_post(url := $1, body := $2, headers := $3)' into v_req using v_url, v_body, v_hdr;
  end;
  return v_req;
end;
$$;
revoke execute on function public.sys_ai_post(text, jsonb, boolean) from public, anon, authenticated;

-- the old invoice / voice entry (122), same checks, new sender
create or replace function public.sys_ai_start(p_kind text, p_mime text, p_data text, p_hint text default null)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me     text := public.sys_my_email();
  v_key    text := public.sys_ai_cfg('gemini_api_key', null);
  v_model  text := public.sys_ai_cfg('gemini_model', 'gemini-flash-latest');
  v_lim_u  int  := public.sys_ai_cfg('ai_daily_limit_user', '40')::int;
  v_lim_t  int  := public.sys_ai_cfg('ai_daily_limit_total', '400')::int;
  v_day    timestamptz := ((now() at time zone 'Africa/Cairo')::date)::timestamp at time zone 'Africa/Cairo';
  v_used   int;
  v_all    int;
  v_ctx    jsonb := '{}'::jsonb;
  v_hint   text := nullif(btrim(coalesce(p_hint, '')), '');
  v_body   jsonb;
  v_req    bigint;
  v_id     uuid;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  if p_kind is null or p_kind not in ('invoice','voice') then raise exception 'bad kind'; end if;
  if not public.sys_ai_can(p_kind) then raise exception 'not allowed'; end if;
  if p_kind = 'invoice' and coalesce(p_mime, '') not in ('image/jpeg','image/png','image/webp') then raise exception 'bad file type'; end if;
  if p_kind = 'voice' and coalesce(p_mime, '') not in ('audio/wav','audio/webm','audio/ogg','audio/mp3','audio/mpeg','audio/aac','audio/m4a','audio/flac') then raise exception 'bad file type'; end if;
  if v_hint is not null and v_hint not in ('money','purchase','followup','task') then v_hint := null; end if;
  if coalesce(length(p_data), 0) < 100 then raise exception 'empty file'; end if;
  if length(p_data) > 6000000 then raise exception 'file too big'; end if;
  if p_data !~ '^[A-Za-z0-9+/=\s]+$' then raise exception 'bad file'; end if;
  if v_key is null then raise exception 'ai not configured'; end if;
  if to_regproc('net.http_post') is null then raise exception 'ai not available'; end if;
  delete from public.sys_ai_sends where sent_at < now() - interval '15 minutes';   -- jobs nobody waited for
  perform pg_advisory_xact_lock(hashtext('sys_ai_start'));   -- the daily counters can't be raced
  select count(*) filter (where j.email = v_me), count(*) into v_used, v_all from public.sys_ai_jobs j where j.created_at >= v_day;
  if v_used >= v_lim_u then raise exception 'daily limit reached: %', v_lim_u; end if;
  if v_all >= v_lim_t then raise exception 'company daily limit reached: %', v_lim_t; end if;

  if p_kind = 'voice' then
    if public.sys_finance_can() then
      v_ctx := v_ctx || jsonb_build_object('accounts', (select string_agg('«' || b.account || '»', '، ' order by b.sort_order) from public.sys_balances b));
    end if;
    v_ctx := v_ctx || jsonb_build_object('people', (select string_agg(distinct '«' || public.sys_name_of(x.e) || '»', '، ')
                        from (select a.email as e from public.sys_admins a union select p.email from public.sys_permissions p) x));
  end if;
  v_body := jsonb_build_object(
    'contents', jsonb_build_array(jsonb_build_object('role', 'user', 'parts', jsonb_build_array(
        jsonb_build_object('text', public.sys_ai_prompt(p_kind, v_hint, v_ctx)),
        jsonb_build_object('inline_data', jsonb_build_object('mime_type', p_mime, 'data', regexp_replace(p_data, '\s', '', 'g')))))));
  v_req := public.sys_ai_post(v_model, v_body, true);
  insert into public.sys_ai_jobs (email, kind, hint, model, request_id, bytes) values (v_me, p_kind, v_hint, v_model, v_req, length(p_data))
  returning id into v_id;
  insert into public.sys_ai_sends (job_id, contents, models) values (v_id, v_body, array[v_model]);
  return json_build_object('job', v_id, 'left_today', v_lim_u - v_used - 1);
end;
$$;
revoke execute on function public.sys_ai_start(text, text, text, text) from public, anon;
grant execute on function public.sys_ai_start(text, text, text, text) to authenticated;
-- photo / voice capture (124), same checks, new sender
create or replace function public.sys_ai_capture(p_mode text, p_target text, p_files jsonb)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_me     text := public.sys_my_email();
  v_key    text := public.sys_ai_cfg('gemini_api_key', null);
  v_model  text := public.sys_ai_cfg('gemini_model', 'gemini-flash-latest');
  v_lim_u  int  := public.sys_ai_cfg('ai_daily_limit_user', '40')::int;
  v_lim_t  int  := public.sys_ai_cfg('ai_daily_limit_total', '400')::int;
  v_day    timestamptz := ((now() at time zone 'Africa/Cairo')::date)::timestamp at time zone 'Africa/Cairo';
  v_used   int;
  v_all    int;
  v_allow  text[];
  v_ctx    jsonb := '{}'::jsonb;
  v_parts  jsonb := '[]'::jsonb;
  f        jsonb;
  v_n      int := 0;
  v_bytes  int := 0;
  v_mime   text;
  v_body   jsonb;
  v_req    bigint;
  v_id     uuid;
begin
  if v_me = '' then raise exception 'not signed in'; end if;
  if p_mode is null or p_mode not in ('photo','voice') then raise exception 'bad kind'; end if;
  select coalesce(array_agg(t order by o), '{}') into v_allow
    from unnest(array['purchase','money','client','stock','install','task','note']) with ordinality as x(t, o) where public.sys_ai_target_ok(t);
  if p_target = 'auto' then
    if p_mode <> 'voice' then raise exception 'choose a target'; end if;
    if cardinality(v_allow) = 0 then raise exception 'not allowed'; end if;
  elsif p_target is null or not (p_target = any(v_allow)) then raise exception 'not allowed';
  end if;
  if jsonb_typeof(coalesce(p_files, 'null'::jsonb)) <> 'array' then raise exception 'empty file'; end if;
  for f in select value from jsonb_array_elements(p_files) loop
    v_mime := f ->> 'mime'; v_n := v_n + 1; v_bytes := v_bytes + coalesce(length(f ->> 'data'), 0);
    if p_mode = 'photo' and coalesce(v_mime, '') not in ('image/jpeg','image/png','image/webp','application/pdf') then raise exception 'bad file type'; end if;
    if p_mode = 'voice' and coalesce(v_mime, '') not in ('audio/wav','audio/webm','audio/ogg','audio/mp3','audio/mpeg','audio/aac','audio/m4a','audio/flac') then raise exception 'bad file type'; end if;
    if coalesce(length(f ->> 'data'), 0) < 100 then raise exception 'empty file'; end if;
    if (f ->> 'data') !~ '^[A-Za-z0-9+/=\s]+$' then raise exception 'bad file'; end if;
    v_parts := v_parts || jsonb_build_array(jsonb_build_object('inline_data', jsonb_build_object('mime_type', v_mime, 'data', regexp_replace(f ->> 'data', '\s', '', 'g'))));
  end loop;
  if v_n = 0 then raise exception 'empty file'; end if;
  if (p_mode = 'photo' and v_n > 6) or (p_mode = 'voice' and v_n > 1) then raise exception 'too many files'; end if;
  if v_bytes > 9000000 then raise exception 'file too big'; end if;
  if v_key is null then raise exception 'ai not configured'; end if;
  if to_regproc('net.http_post') is null then raise exception 'ai not available'; end if;
  delete from public.sys_ai_sends where sent_at < now() - interval '15 minutes';   -- jobs nobody waited for
  perform pg_advisory_xact_lock(hashtext('sys_ai_start'));
  select count(*) filter (where j.email = v_me), count(*) into v_used, v_all from public.sys_ai_jobs j where j.created_at >= v_day;
  if v_used >= v_lim_u then raise exception 'daily limit reached: %', v_lim_u; end if;
  if v_all >= v_lim_t then raise exception 'company daily limit reached: %', v_lim_t; end if;

  if public.sys_finance_can() and (p_target in ('money','auto')) then
    v_ctx := v_ctx || jsonb_build_object('accounts', (select string_agg('«' || b.account || '»', '، ' order by b.sort_order) from public.sys_balances b));
  end if;
  if p_target in ('task','install','auto') then
    v_ctx := v_ctx || jsonb_build_object('people', (select string_agg(distinct '«' || public.sys_name_of(x.e) || '»', '، ')
                        from (select a.email as e from public.sys_admins a union select p.email from public.sys_permissions p) x));
  end if;
  v_body := jsonb_build_object(
    'contents', jsonb_build_array(jsonb_build_object('role', 'user', 'parts',
        jsonb_build_array(jsonb_build_object('text', public.sys_ai_prompt2(p_mode, p_target, v_allow, v_ctx))) || v_parts)));
  v_req := public.sys_ai_post(v_model, v_body, true);
  insert into public.sys_ai_jobs (email, kind, hint, model, request_id, bytes) values (v_me, p_mode, p_target, v_model, v_req, v_bytes)
  returning id into v_id;
  insert into public.sys_ai_sends (job_id, contents, models) values (v_id, v_body, array[v_model]);
  return json_build_object('job', v_id, 'left_today', v_lim_u - v_used - 1);
end;
$$;
revoke execute on function public.sys_ai_capture(text, text, jsonb) from public, anon;
grant execute on function public.sys_ai_capture(text, text, jsonb) to authenticated;
-- the page asks every ~1.5s. pending -> done | error. A timeout moves to the fallback model once; a 400 about thinking is re-sent without it.
create or replace function public.sys_ai_result(p_job uuid)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  j       public.sys_ai_jobs;
  s       public.sys_ai_sends;
  r       record;
  v_txt   text;
  v_res   jsonb;
  v_err   text;
  v_msg   text;
  v_late  boolean := false;
  v_wait  int := coalesce(nullif(public.sys_ai_cfg('ai_timeout_ms', '30000'), '')::int, 30000) / 1000 + 15;
  v_fb    text := public.sys_ai_cfg('gemini_fallback_model', 'gemini-flash-lite-latest');
  v_next  text;
  v_think boolean;
  v_req   bigint;
begin
  select * into j from public.sys_ai_jobs x where x.id = p_job and x.email = public.sys_my_email() for update;
  if not found then raise exception 'not allowed'; end if;
  if j.status <> 'pending' then return json_build_object('status', j.status, 'result', j.result, 'error', j.error, 'kind', j.kind, 'model', j.model); end if;
  select * into s from public.sys_ai_sends x where x.job_id = j.id;
  begin
    execute 'select status_code, content, timed_out, error_msg from net._http_response where id = $1' into r using j.request_id;
  exception when others then r := null;
  end;
  if r is null or (r.status_code is null and not coalesce(r.timed_out, false) and r.error_msg is null) then
    -- no answer yet: pg_net gives up at 30s, so 45s of silence counts as a timeout too
    if coalesce(s.sent_at, j.created_at) > now() - make_interval(secs => v_wait) then
      return json_build_object('status', 'pending', 'kind', j.kind, 'model', j.model, 'attempt', coalesce(s.attempt, 1));
    end if;
    v_late := true; v_err := 'network: no answer in ' || v_wait || 's';
  elsif coalesce(r.timed_out, false) or r.error_msg is not null then
    v_late := true; v_err := 'network: ' || coalesce(r.error_msg, 'timeout');
  elsif r.status_code <> 200 then
    begin v_msg := coalesce(r.content::jsonb #>> '{error,message}', left(r.content, 300));
    exception when others then v_msg := left(coalesce(r.content, ''), 300); end;
    v_err := 'gemini ' || r.status_code || ': ' || coalesce(v_msg, '');
    if r.status_code = 400 and s.job_id is not null and s.thinking and v_msg ~* 'think' then
      v_next := j.model; v_think := false;   -- this model doesn't take our thinkingConfig: same model, without it
    end if;
  else
    begin
      -- every text part of the first answer (thinking parts are skipped), then strip ```json fences if the model added them
      select string_agg(p ->> 'text', '' order by o) into v_txt
        from jsonb_array_elements(r.content::jsonb #> '{candidates,0,content,parts}') with ordinality as t(p, o)
       where p ? 'text' and coalesce((p ->> 'thought')::boolean, false) = false;
      v_txt := btrim(regexp_replace(regexp_replace(coalesce(v_txt, ''), '^\s*```(json)?', ''), '```\s*$', ''));
      v_res := v_txt::jsonb;
      if jsonb_typeof(v_res) <> 'object' then raise exception 'not an object'; end if;
    exception when others then
      v_err := 'unreadable answer';
      begin v_err := v_err || coalesce(' (' || (r.content::jsonb #>> '{candidates,0,finishReason}') || ')', '');
      exception when others then null; end;
    end;
  end if;
  -- slow model -> the fallback model, once
  if v_late and s.job_id is not null and v_fb ~ '^[A-Za-z0-9._-]+$' and not (v_fb = any(s.models)) then
    v_next := v_fb; v_think := s.thinking;
  end if;
  if v_next is not null and s.attempt < 3 then
    begin
      v_req := public.sys_ai_post(v_next, s.contents, v_think);
    exception when others then v_req := null;
    end;
    if v_req is not null then
      update public.sys_ai_sends set models = models || v_next, thinking = v_think, attempt = attempt + 1, sent_at = now() where job_id = j.id;
      update public.sys_ai_jobs set request_id = v_req, model = v_next where id = j.id;
      return json_build_object('status', 'pending', 'kind', j.kind, 'model', v_next, 'attempt', s.attempt + 1,
        'note', case when v_late then 'retry_fallback' else 'retry_no_thinking' end);
    end if;
  end if;
  delete from public.sys_ai_sends where job_id = j.id;
  if v_err is not null then
    if s.job_id is not null then v_err := v_err || ' [' || array_to_string(s.models, ' → ') || ']'; end if;
    update public.sys_ai_jobs set status = 'error', error = left(v_err, 500), finished_at = now() where id = j.id;
    return json_build_object('status', 'error', 'error', left(v_err, 500), 'kind', j.kind, 'model', j.model);
  end if;
  update public.sys_ai_jobs set status = 'done', result = v_res, finished_at = now() where id = j.id;
  return json_build_object('status', 'done', 'result', v_res, 'kind', j.kind, 'model', j.model);
end;
$$;
revoke execute on function public.sys_ai_result(uuid) from public, anon;
grant execute on function public.sys_ai_result(uuid) to authenticated;

-- #####################################################################################
-- ## the database must now match this version exactly
-- #####################################################################################
do $reconcile$
declare
  e       jsonb := (select j from sys__expected);
  v_strict boolean := true;
  r record; t record; x jsonb; v_cur record; v_tbl text; v_n bigint; v_bad text := '';
begin
  if e = '{}'::jsonb then return; end if;

  -- ---- functions ----
  for r in select p.oid, p.proname, pg_get_function_identity_arguments(p.oid) as ident, pg_get_function_result(p.oid) as res, p.pronargdefaults as nd
             from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'sys\_%' and p.prokind = 'f' loop
    if not exists (select 1 from jsonb_array_elements(e -> 'functions') f
                    where f ->> 'name' = r.proname and f ->> 'ident' = r.ident and f ->> 'res' = r.res and (f ->> 'nd')::int = r.nd) then
      if v_strict then raise warning 'sys function %(%) returns % is not part of this version', r.proname, r.ident, r.res; continue; end if;
      for t in select tg.tgname, tg.tgrelid::regclass::text as rel from pg_trigger tg where tg.tgfoid = r.oid and not tg.tgisinternal loop
        execute format('drop trigger %I on %s', t.tgname, t.rel);
      end loop;
      begin
        execute format('drop function public.%I(%s)', r.proname, r.ident);
        raise notice 'old install: dropped function %(%) returns % — recreated below', r.proname, r.ident, r.res;
      exception when dependent_objects_still_exist then   -- something (a policy, a view) uses it: left for CREATE OR REPLACE to decide
        raise notice 'old install: function %(%) is in use and was left in place', r.proname, r.ident;
      end;
    end if;
  end loop;
  if v_strict then
    for x in select * from jsonb_array_elements(e -> 'functions') loop
      if not exists (select 1 from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname = x ->> 'name') then
        v_bad := v_bad || format(E'\n  missing function %s(%s)', x ->> 'name', x ->> 'ident');
      end if;
    end loop;
  end if;

  -- ---- columns ----
  for x in select * from jsonb_array_elements(e -> 'columns') loop
    v_tbl := x ->> 't';
    if to_regclass('public.' || quote_ident(v_tbl)) is null then
      if v_strict then v_bad := v_bad || E'\n  missing table ' || v_tbl; end if;
      continue;
    end if;
    select format_type(a.atttypid, a.atttypmod) as typ, a.attnotnull as nn, pg_get_expr(d.adbin, d.adrelid) as def, a.attidentity::text as idn into v_cur
      from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
     where a.attrelid = ('public.' || quote_ident(v_tbl))::regclass and a.attname = x ->> 'c' and not a.attisdropped;
    if not found then
      execute format('alter table public.%I add column %I %s%s%s%s', v_tbl, x ->> 'c', x ->> 'type',
        case when x ->> 'idn' = 'a' then ' generated always as identity' when x ->> 'idn' = 'd' then ' generated by default as identity' else '' end,
        case when x ->> 'def' is not null then ' default ' || (x ->> 'def') else '' end,
        case when (x ->> 'nn')::boolean then ' not null' else '' end);
      raise notice 'old install: added column %.%', v_tbl, x ->> 'c';
      continue;
    end if;
    if v_cur.typ <> x ->> 'type' then
      execute format('select count(*) from public.%I where %I is not null', v_tbl, x ->> 'c') into v_n;
      if v_n > 0 then
        v_bad := v_bad || format(E'\n  column %s.%s is %s (expected %s) and holds data', v_tbl, x ->> 'c', v_cur.typ, x ->> 'type');
        continue;
      end if;
      execute format('alter table public.%I alter column %I drop default', v_tbl, x ->> 'c');
      execute format('alter table public.%I alter column %I type %s using null', v_tbl, x ->> 'c', x ->> 'type');
      v_cur.def := null;
      raise notice 'old install: column %.% changed from % to % (it was empty)', v_tbl, x ->> 'c', v_cur.typ, x ->> 'type';
    end if;
    if x ->> 'idn' = '' and v_cur.def is distinct from (x ->> 'def') then
      if x ->> 'def' is null then execute format('alter table public.%I alter column %I drop default', v_tbl, x ->> 'c');
      else execute format('alter table public.%I alter column %I set default %s', v_tbl, x ->> 'c', x ->> 'def'); end if;
    end if;
    if (x ->> 'nn')::boolean and not v_cur.nn then
      execute format('alter table public.%I alter column %I set not null', v_tbl, x ->> 'c');
    elsif v_cur.nn and not (x ->> 'nn')::boolean then
      execute format('alter table public.%I alter column %I drop not null', v_tbl, x ->> 'c');
    end if;
  end loop;
  -- a column this version does not know must not block its inserts (the column and its values stay)
  for r in select c.relname, a.attname from pg_class c join pg_attribute a on a.attrelid = c.oid
            left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
            where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and a.attnum > 0 and not a.attisdropped and a.attnotnull
              and d.adbin is null and a.attidentity = ''
              and exists (select 1 from jsonb_array_elements(e -> 'columns') k where k ->> 't' = c.relname)
              and not exists (select 1 from jsonb_array_elements(e -> 'columns') k where k ->> 't' = c.relname and k ->> 'c' = a.attname)
              and not exists (select 1 from pg_constraint pk where pk.conrelid = c.oid and pk.contype = 'p' and a.attnum = any (pk.conkey)) loop
    execute format('alter table public.%I alter column %I drop not null', r.relname, r.attname);
    raise notice 'old install: %.% is not used by this version — made optional', r.relname, r.attname;
  end loop;

  -- ---- constraints ----
  for r in select c.relname, con.conname, pg_get_constraintdef(con.oid) as def from pg_constraint con join pg_class c on c.oid = con.conrelid
            where c.relnamespace = 'public'::regnamespace and con.contype = 'c'
              and exists (select 1 from jsonb_array_elements(e -> 'columns') k where k ->> 't' = c.relname)
              and not exists (select 1 from jsonb_array_elements(e -> 'constraints') k where k ->> 't' = c.relname and k ->> 'def' = pg_get_constraintdef(con.oid)) loop
    execute format('alter table public.%I drop constraint %I', r.relname, r.conname);
    raise notice 'old install: dropped check % on % (%)', r.conname, r.relname, r.def;
  end loop;
  for x in select * from jsonb_array_elements(e -> 'constraints') loop
    v_tbl := x ->> 't';
    if to_regclass('public.' || quote_ident(v_tbl)) is null then continue; end if;
    if exists (select 1 from pg_constraint con where con.conrelid = ('public.' || quote_ident(v_tbl))::regclass and pg_get_constraintdef(con.oid) = x ->> 'def') then continue; end if;
    if x ->> 'ref' is not null and to_regclass('public.' || quote_ident(x ->> 'ref')) is null then continue; end if;   -- its other table comes later
    -- another primary key than today's, and nothing points at it: the key (not the table, not the rows) is replaced
    if x ->> 'type' = 'p' then
      select con.conname into r from pg_constraint con where con.conrelid = ('public.' || quote_ident(v_tbl))::regclass and con.contype = 'p';
      if found and not exists (select 1 from pg_constraint fk where fk.contype = 'f' and fk.confrelid = ('public.' || quote_ident(v_tbl))::regclass) then
        execute format('alter table public.%I drop constraint %I', v_tbl, r.conname);
        raise notice 'old install: primary key of % replaced', v_tbl;
      end if;
    end if;
    if x ->> 'type' in ('p', 'u') and exists (select 1 from pg_constraint con where con.conrelid = ('public.' || quote_ident(v_tbl))::regclass and con.conname = x ->> 'name') then
      raise warning 'constraint % on % is not the expected % — left as it is', x ->> 'name', v_tbl, x ->> 'def'; continue;
    end if;
    execute format('alter table public.%I add constraint %I %s', v_tbl,
      case when exists (select 1 from pg_constraint con where con.conrelid = ('public.' || quote_ident(v_tbl))::regclass and con.conname = x ->> 'name')
           then left(x ->> 'name', 55) || '_v2' else x ->> 'name' end, x ->> 'def');
    raise notice 'old install: added constraint % on %', x ->> 'name', v_tbl;
  end loop;

  -- ---- indexes (the script creates them by name with IF NOT EXISTS: an old one with the same name and another shape must go first) ----
  for x in select * from jsonb_array_elements(e -> 'indexes') loop
    if to_regclass('public.' || quote_ident(x ->> 't')) is null then continue; end if;
    if to_regclass('public.' || quote_ident(x ->> 'name')) is not null
       and pg_get_indexdef(('public.' || quote_ident(x ->> 'name'))::regclass) <> x ->> 'def' then
      execute format('drop index public.%I', x ->> 'name');
      raise notice 'old install: index % rebuilt', x ->> 'name';
    end if;
    if v_strict and to_regclass('public.' || quote_ident(x ->> 'name')) is null then execute x ->> 'def'; end if;
  end loop;

  -- ---- triggers this version does not have (strict pass only: by then the current ones exist) ----
  if v_strict then
    for r in select tg.tgname, c.relname from pg_trigger tg join pg_class c on c.oid = tg.tgrelid
              where c.relnamespace = 'public'::regnamespace and not tg.tgisinternal
                and exists (select 1 from jsonb_array_elements(e -> 'columns') k where k ->> 't' = c.relname)
                and not exists (select 1 from jsonb_array_elements(e -> 'triggers') k where k ->> 't' = c.relname and k ->> 'name' = tg.tgname) loop
      execute format('drop trigger %I on public.%I', r.tgname, r.relname);
      raise notice 'old install: dropped old trigger % on %', r.tgname, r.relname;
    end loop;
  end if;

  if v_bad <> '' then raise exception 'STOP — the database does not match this version of the system (nothing was changed):%', v_bad; end if;
end $reconcile$;


-- #####################################################################################
-- ## Tuya Suez: settings of this deployment
-- #####################################################################################
-- Push: the sender is the Cloudflare Pages Function /api/sys-push on jaguarsmart.com.
-- The two VAPID keys are left EMPTY on purpose — Abdallah fills them in (see supabase/tuya-system/README.md).
-- A second Run never overwrites a value that is already there.
insert into public.sys_config (key, value) values
  ('push_url',      'https://jaguarsmart.com/api/sys-push'),
  ('vapid_public',  ''),
  ('vapid_private', '')
on conflict (key) do nothing;

-- the first and only admin, and the only one who sees the money card (Omar and Ahmed Mostafa are added later from the app)
insert into public.sys_admins (email, added_by) values ('abdallahsad35@gmail.com', 'tuya-suez system install')
on conflict do nothing;
insert into public.sys_config (key, value) values ('finance_viewers', 'abdallahsad35@gmail.com') on conflict (key) do nothing;

-- product images of the Tuya Suez system: their own public bucket (Jaguar's buckets are not touched)
do $$
begin
  if to_regclass('storage.buckets') is null then return; end if;
  begin
    insert into storage.buckets (id, name, public) values ('ts-product-images', 'ts-product-images', true) on conflict (id) do nothing;
  exception when others then
    raise notice 'tuya-suez system: bucket ts-product-images was not created (%) — create it by hand (public)', sqlerrm;
  end;
end $$;

-- ---------- last check: the system holds exactly one company and one admin; nothing else may slip in ----------
do $$
declare v text;
begin
  select string_agg(c.id, ', ') into v from public.sys_companies c;
  if v is distinct from 'tuya-suez' then raise exception 'unexpected companies in sys_companies: %', v; end if;
  raise notice 'tuya-suez system: installed. admins = %, finance_viewers = %',
    (select string_agg(a.email, ', ') from public.sys_admins a),
    (select c.value from public.sys_config c where c.key = 'finance_viewers');
end $$;

commit;

-- ---------------------------------------------------------------------------------------
-- بعد الـ Run (يدوي، عبدالله بس):
-- 1) pg_net لازم تكون مفعّلة (Database ← Extensions ← pg_net) عشان الإشعارات و«سجّل بالصوت».
-- 2) مفاتيح VAPID (جديدة لتويا سويس — مش مفاتيح AIX):
--      update public.sys_config set value = '<VAPID public key>'  where key = 'vapid_public';
--      update public.sys_config set value = '<VAPID private key>' where key = 'vapid_private';
-- 3) اختياري: مفتاح Gemini لـ «سجّل بالصوت / شراء من صورة»:
--      insert into public.sys_config (key, value) values ('gemini_api_key', '<key>') on conflict (key) do update set value = excluded.value;
-- 4) اختياري (pg_cron): select cron.schedule('sys-tasks-overdue', '*/15 * * * *', $$select public.sys_tasks_scan_overdue()$$);
