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
