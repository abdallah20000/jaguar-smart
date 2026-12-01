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
