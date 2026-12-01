-- Test fixture: the state found on snrsfpprlynixotjipmo on 2026-12-01 — an OLDER install of the system that is in no repo:
-- 12 sys_ tables (all empty but sys_admins) and 37 sys_ functions, no sys_companies. The exact old columns are not known,
-- so this fixture is deliberately WORSE than what was reported: missing columns, another column type, an unknown NOT NULL
-- column, an old check, an old index and an old trigger, changed return types and argument lists.
create table public.sys_admins (email text primary key, added_at timestamptz not null default now());
insert into public.sys_admins (email) values ('abdallahsad35@gmail.com');
create table public.sys_permissions (company text not null check (company in ('aix')), email text not null,
  module text not null check (module in ('users','tasks','inventory')), level text not null check (level in ('view','edit','approve')),
  primary key (company, email, module));
create table public.sys_audit (id bigint generated always as identity primary key, at timestamptz not null default now(),
  actor text, action text not null, target text, details text);                       -- details is jsonb now; company is missing
create table public.sys_warehouses (id uuid primary key default gen_random_uuid(), company text not null, name text not null,
  active boolean not null default true, created_at timestamptz not null default now(), old_code text not null);   -- unknown NOT NULL column
create table public.sys_items (id uuid primary key default gen_random_uuid(), company text not null, code text, name text not null,
  unit text not null default 'قطعة', min_qty numeric, active boolean not null default true, created_at timestamptz not null default now());
create index sys_items_company_idx on public.sys_items (name);                        -- same name, another shape
create table public.sys_stock (item_id uuid not null references public.sys_items(id), warehouse_id uuid not null references public.sys_warehouses(id),
  qty numeric not null default 0, primary key (item_id, warehouse_id));
create table public.sys_moves (id uuid primary key default gen_random_uuid(), at timestamptz not null default now(), company text not null,
  item_id uuid not null references public.sys_items(id), warehouse_id uuid not null references public.sys_warehouses(id),
  kind text not null check (kind in ('in','out')), qty numeric not null, by_email text);
create table public.sys_counts (id uuid primary key default gen_random_uuid(), company text not null,
  warehouse_id uuid not null references public.sys_warehouses(id), status text not null default 'draft', created_at timestamptz not null default now());
create table public.sys_count_lines (count_id uuid not null references public.sys_counts(id) on delete cascade,
  item_id uuid not null references public.sys_items(id), counted numeric, primary key (count_id, item_id));
create table public.sys_push_subs (endpoint text primary key, email text not null, p256dh text not null, auth text not null);
create table public.sys_notifications (id uuid primary key default gen_random_uuid(), email text not null, title text not null, body text,
  created_at timestamptz not null default now(), read_at timestamptz);
create table public.sys_config (key text primary key, value text);

do $$
declare f text;
begin
  -- same name, but another return type or argument list than today
  create function public.sys_people() returns table (email text, is_admin boolean, perms jsonb) language sql as 'select null::text, null::boolean, null::jsonb';
  create function public.sys_me() returns jsonb language sql as 'select null::jsonb';
  create function public.sys_transfer(p_company text, p_item uuid, p_from uuid, p_to uuid, p_qty numeric) returns void language sql as 'select';
  create function public.sys_warehouse_save(p_company text, p_id uuid, p_name text, p_location text) returns uuid language sql as 'select null::uuid';
  create function public.sys_items_list(p_co text, p_wh uuid) returns setof public.sys_items language sql as 'select * from public.sys_items';
  create function public.sys_count_get(p uuid) returns jsonb language sql as 'select null::jsonb';
  create function public.sys_count_post(p uuid) returns void language sql as 'select';
  create function public.sys_count_set(p uuid, i uuid, n numeric) returns void language sql as 'select';
  create function public.sys_count_start(c text, w uuid) returns uuid language sql as 'select null::uuid';
  create function public.sys_notifications_list(p_limit int) returns setof public.sys_notifications language sql as 'select * from public.sys_notifications';
  create function public.sys_activity_list(p_limit int) returns setof public.sys_audit language sql as 'select * from public.sys_audit';
  create function public.sys_can(p_company text, p_module text, p_level text) returns boolean language sql stable as 'select false';
  create function public.sys_is_admin() returns boolean language sql stable as 'select false';
  create function public.sys_my_email() returns text language sql stable as $f$ select ''::text $f$;
  create function public.sys_rank(p_level text) returns int language sql immutable as 'select 0';
  -- the rest of the 37, same shape as far as reported
  foreach f in array array[
    'sys_audit_list(p_limit int) returns setof public.sys_audit', 'sys_company_label(p_company text) returns text', 'sys_counts_list(p_company text) returns json',
    'sys_import_legacy(p_company text) returns json', 'sys_item_save(a text, b uuid, c text, d text, e text, f text, g numeric) returns uuid',
    'sys_log(a text, b text, c text, d jsonb) returns void', 'sys_low_stock(p_company text) returns json',
    'sys_move(a text, b uuid, c uuid, d text, e numeric, f text, g text) returns json', 'sys_moves_list(a text, b uuid, c int) returns json',
    'sys_notifications_read(p_ids uuid[]) returns int', 'sys_notify(a text, b text[], c text, d text, e text, f text, g jsonb) returns void',
    'sys_push_dispatch(p_id uuid) returns void', 'sys_push_subscribe(a text, b text, c text) returns void', 'sys_push_unsubscribe(a text) returns void',
    'sys_recipients(a text, b text, c text) returns text[]', 'sys_set_admin(a text, b boolean) returns void',
    'sys_set_permission(a text, b text, c text, d text) returns void', 'sys_warehouses_list(p_company text) returns json'] loop
    execute format('create function public.%s language plpgsql as %L', f, case when f like '%returns void' then 'begin end' when f like '%setof%' then 'begin return; end' else 'begin return null; end' end);
  end loop;
  foreach f in array array['sys_trg_admin', 'sys_trg_count', 'sys_trg_move', 'sys_trg_perm'] loop
    execute format('create function public.%I() returns trigger language plpgsql as %L', f, 'begin return new; end');
  end loop;
end $$;
create trigger sys_notify_move after insert on public.sys_moves for each row execute function public.sys_trg_move();
create trigger sys_old_admin_trigger after insert on public.sys_admins for each row execute function public.sys_trg_admin();   -- a name this version does not have
-- the old install's storage policies lean on its functions, as they would on the real project
create policy sys_install_photos_read on storage.objects for select to authenticated using (bucket_id = 'install-photos' and public.sys_can('aix', 'installs', 'view'));
