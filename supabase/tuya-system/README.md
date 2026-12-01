# نظام شركة Tuya Suez (`/tuya-suez/system/`)

نسخة من «نظام الشركة» بتاع AIX (repo `abdallah20000/aix-website`، فولدر `system/`، commit `9562ef8`، لحد migration 128) شغالة على Supabase بتاع جاكور/تويا `snrsfpprlynixotjipmo`، ومنفصلة تماماً عن AIX (مشروع Supabase تاني، مفاتيح push تانية، config تاني).

## الملفات

| الملف | إيه ده |
|---|---|
| `tuya_suez_system_114_126.sql` | **السكريبت الجاهز**: migrations 114→126 بتاعة AIX في ملف واحد لتويا. يتشغّل باليد في SQL Editor بتاع `snrsfpprlynixotjipmo`. transaction واحدة، وآمن لو اتشغّل مرتين. |
| `tuya_suez_127_128.sql` | «جدولي» (كالندر يوم/أسبوع/شهر + «المطلوب مننا» + «حوّل لـ»): migrations 127 و128 بتاعة AIX. يتشغّل **فوق** السكريبت الأساسي، transaction واحدة، آمن مرتين. بعده السكريبت الأساسي بيرفض يتشغّل تاني (مش محتاجه). |
| `build.mjs` + `parts/` | المولّد. ما تعدّلش الـ SQL بإيدك: `node supabase/tuya-system/build.mjs <aix-website/supabase/migrations>` |
| `test/run.sh` | اختبار محلي على Postgres فاضي، مرتين: مشروع نضيف، ومشروع عليه التركيب القديم (stubs + سكيما المشروع 001→112 + السكريبت مرتين + `smoke.sql`) |
| `test/push.test.mjs` | اختبار دالة الـ push (تشفير RFC 8291 + توقيع VAPID) من غير ما يبعت حاجة |
| `site/tuya-suez/system/config.js` | **الملف الوحيد اللي بيختلف بين نشرة ونشرة**: Supabase URL + anon key، الشركة، البراندنج، قالب عرض السعر PDF |
| `functions/api/sys-push.js` | دالة الإشعارات على Cloudflare Pages (بدل Netlify) |

## الفصل عن جاكور

الجداول القديمة (`leads, follow_ups, quotations, quotation_items, products, inventory_items, installations, installation_items, installation_photos, team_members`) مشتركة بين جاكور وتويا ومتفصلة بعمود `company` (migration 004). دوال النظام `sys_*` بتعدّي الـ RLS (SECURITY DEFINER)، فكل دالة بتقرا وتكتب من view اسمه `sys_l_<الجدول>` فيه صفوف `company = 'tuya-suez'` بس ومعاه `WITH CHECK OPTION`. يعني صف جاكور مستحيل يتقري أو يتكتب من نظام تويا، حتى لو الدالة فيها غلطة.

السكريبت بيقف من أول سطر لو جدول من دول مش موجود أو مالوش عمود `company`.

## تركيب قديم للنظام على نفس القاعدة

القاعدة الحقيقية كان عليها نسخة أقدم من النظام (12 جدول `sys_` فاضيين + 37 دالة) مش موجودة في أي repo. السكريبت بيتعامل معاها لوحده (`parts/reconcile.sql`): أي دالة `sys_` توقيعها أو الـ return type بتاعها اختلف بتتشال وتتعمل تاني، وأي عمود ناقص بيتضاف، والـ checks القديمة بتتبدّل. دوال و constraints بس — ولا جدول ولا عمود ولا صف بيتمسح. الشكل المطلوب متسجّل في `parts/expected_schema.json` (بيتولّد من `test/run.sh`)، والحالة القديمة للاختبار في `test/old_install.sql`.

## اللي بيتغيّر في الجداول القديمة (إضافة بس)

- `leads.created_by` وأربع أعمدة في `quotations` (`discount_status`, `discount_requested_by`, `discount_requested_at`, `discount_note`). كلها فاضية.
- trigger واحد على `quotations`: أعمدة الخصم دي بتتكتب من دوال النظام بس.
- ولا صف قديم بيتعدّل أو بيتمسح. الـ CRM القديم مش بيبعت الأعمدة دي، فبيفضل شغال زي ما هو.

## بعد الـ Run (عبدالله)

1. `pg_net` مفعّلة (Database ← Extensions).
2. مفاتيح VAPID الجديدة (مكانها موجود وفاضي في `sys_config`):
   ```sql
   update public.sys_config set value = '<public>'  where key = 'vapid_public';
   update public.sys_config set value = '<private>' where key = 'vapid_private';
   ```
3. اختياري: `gemini_api_key` في `sys_config` لـ «سجّل بالصوت»، و `pg_cron` لفحص المهام المتأخرة.
4. في Supabase ← Authentication ← URL Configuration: ضيف `https://jaguarsmart.com/tuya-suez/system/` في Redirect URLs (لينك تأكيد الإيميل ونسيت الباسورد).

## فروق عن AIX

- الشركة الوحيدة `tuya-suez`. أول أدمن و `finance_viewers`: `abdallahsad35@gmail.com` بس.
- الخصم محتاج موافقة بس لو الإجمالي زاد عن 30% (قرار عبدالله، زي تويا القديم؛ AIX 20%). الرقم في المولّد وفي `config.js` (`discountApprovalAbove`) ولازم يفضلوا زي بعض.
- حالة العميل `visit_scheduled` اتشالت (الـ check constraint بتاع `leads` المشترك مش بيقبلها).
- «مهام العملاء التلقائية» و«القرارات» في AIX معتمدة على دوال (`complete_task`, `decide`) وجداول من CRM بتاع AIX مش موجودة في أي repo. الجداول اتعملت فاضية هنا (`sys_l_tasks`, `sys_l_interactions`, `sys_l_decisions`, `sys_l_app_settings`)، والشاشتين بيفتحوا فاضيين.
- «حسابات جديدة مستنية صلاحية» بتعرض اللي سجّل من النظام ده بس (المشروع فيه مستخدمين متجر الخامات وباقي التطبيقات).
- صور التركيبات في نفس bucket `install-photos`، بس مستخدم النظام بيوصل لصور تركيبات تويا بس. صور المنتجات في bucket جديد `ts-product-images`.
- بيانات AIX التجريبية (فاتورة الصين) مش موجودة.
