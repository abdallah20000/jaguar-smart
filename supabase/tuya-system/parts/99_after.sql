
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
