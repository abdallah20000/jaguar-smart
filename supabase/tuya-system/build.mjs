#!/usr/bin/env node
// Builds ONE SQL script for the Tuya Suez company system out of the AIX system migrations 114..126.
//   node supabase/tuya-system/build.mjs <path to aix-website/supabase/migrations>
// Output: supabase/tuya-system/tuya_suez_system_114_126.sql  (run by hand in the SQL editor of snrsfpprlynixotjipmo)
//
// What changes on the way (everything else is the AIX SQL, untouched):
//   1. company id 'aix' -> 'tuya-suez' (the only company in this deployment); the word AIX in texts -> Tuya Suez.
//   2. The old CRM tables of this project are shared with Jaguar and split by a `company` column (migration 004).
//      The sys_* functions are SECURITY DEFINER (they skip RLS), so every `public.<old table>` they touch is
//      pointed at a view `public.sys_l_<old table>` that only holds company = 'tuya-suez' rows (WITH CHECK OPTION).
//      A Jaguar row can therefore never be read or written from the Tuya Suez system.
//   3. Four AIX-only CRM tables (tasks, interactions, decisions, app_settings) do not exist here: created empty as sys_l_*.
//   4. AIX seed data (the China invoice) is left out. Push goes to the Cloudflare Pages Function.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const src = process.argv[2];
if (!src) { console.error("usage: node build.mjs <aix-website/supabase/migrations>"); process.exit(1); }

const FILES = ["114_sys_users_inventory", "115_sys_notifications", "116_sys_tasks", "117_sys_crm", "118_sys_purchases",
  "119_sys_dashboard", "120_sys_push_keys", "121_sys_team_activity", "122_sys_ai_capture", "123_sys_phase3",
  "124_sys_capture_fast", "125_sys_imports", "126_sys_ai_speed"];

const COMPANY = "tuya-suez", NAME = "Tuya Suez";
// old tables shared with Jaguar (have a company column) -> filtered views
const SHARED = ["leads", "follow_ups", "products", "quotations", "quotation_items", "inventory_items",
  "installations", "installation_items", "installation_photos", "team_members"];
// tables only the AIX CRM has -> new empty tables here
const AIX_ONLY = ["tasks", "interactions", "decisions", "app_settings"];
const LEGACY = new RegExp(`(references\\s+)?\\bpublic\\.(${[...SHARED, ...AIX_ONLY].join("|")})\\b`, "g");

function must(text, from, to, file) {
  if (!text.includes(from)) throw new Error(`${file}: expected text not found: ${from.slice(0, 80)}`);
  return text.split(from).join(to);
}

function transform(name, sql) {
  let s = sql.replace(/\r\n/g, "\n");
  // the file's own header describes the AIX project (its ref, its people, its undo): not true here, so it is left out
  const lines = s.split("\n"); let i = 0;
  while (i < lines.length && (lines[i].startsWith("--") || lines[i].trim() === "")) i++;
  s = lines.slice(i).join("\n");
  // one transaction for the whole script
  s = s.replace(/^begin;[ \t]*$/gm, "").replace(/^commit;[ \t]*$/gm, "");

  if (name.startsWith("114")) {
    s = must(s, "  ('aix', 'AIX', true),\n  ('tuya-suez', 'Tuya Suez', false)\n", `  ('${COMPANY}', '${NAME}', true)\n`, name);
    s = must(s, "'migration 114'", "'tuya-suez system install'", name);
  }
  if (name.startsWith("117")) {
    // this project's auth.users holds the users of every Jaguar app: only people who signed up from this system are listed
    s = must(s, "     where u.email is not null\n       and not exists (select 1 from public.sys_permissions p",
      "     where u.email is not null\n       and u.raw_user_meta_data ->> 'app' = 'tuya-suez-system'\n       and not exists (select 1 from public.sys_permissions p", name);
  }
  if (name.startsWith("117")) {
    // leads.status of this project has no 'visit_scheduled' (check constraint of migration 001, shared with Jaguar)
    s = must(s, "'contacted','visit_scheduled','site_visit'", "'contacted','site_visit'", name);
  }
  if (name.startsWith("117")) {
    // Tuya Suez rule (Abdallah's decision, same as the old Tuya CRM): approval only when the overall discount is above 30% (AIX: 20%)
    for (const [from, to, n] of [["v_tdp > 20 else", "v_tdp > 30 else", 1], ["::numeric > 20\n", "::numeric > 30\n", 1],
                                 ["> 0.2001", "> 0.3001", 2], ["above 20%", "above 30%", 2]]) {
      if (s.split(from).length - 1 !== n) throw new Error(`${name}: expected ${n} x "${from.trim()}", found ${s.split(from).length - 1}`);
      s = s.split(from).join(to);
    }
  }
  if (name.startsWith("118")) {
    // install-photos is one bucket for Jaguar and Tuya Suez: a system user only reaches files of a Tuya Suez installation
    // (the path always starts with the installation id), and product images get their own bucket.
    const own = " and public.sys_l_is_installation((storage.foldername(name))[1])";
    s = must(s, "using (bucket_id = 'install-photos' and public.sys_can('aix', 'installs', 'view'));",
      `using (bucket_id = 'install-photos' and public.sys_can('aix', 'installs', 'view')${own});`, name);
    s = must(s, "with check (bucket_id = 'install-photos' and public.sys_can('aix', 'installs', 'edit'));",
      `with check (bucket_id = 'install-photos' and public.sys_can('aix', 'installs', 'edit')${own});`, name);
    s = must(s, "using (bucket_id = 'install-photos' and public.sys_can('aix', 'installs', 'edit'));",
      `using (bucket_id = 'install-photos' and public.sys_can('aix', 'installs', 'edit')${own});`, name);
    s = s.split("'product-images'").join("'ts-product-images'");
  }
  if (name.startsWith("123")) {
    s = must(s, "c.table_name = 'interactions'", "c.table_name = 'sys_l_interactions'", name);
  }
  if (name.startsWith("125")) {
    // AIX seed data (the China invoice of 30-11-2026) does not belong to Tuya Suez
    const a = s.indexOf("-- =====================================================================================\n-- 5) seed: the China invoice");
    if (a < 0) throw new Error("125: seed block not found");
    s = s.slice(0, a) + "-- (the AIX seed invoice of migration 125 is left out for Tuya Suez)\n";
  }

  s = s.replace(LEGACY, (m, ref, t) => ref ? m : `public.sys_l_${t}`);
  s = s.split("'aix'").join(`'${COMPANY}'`);
  s = s.split("xenrnhgxwhujyvtpwmsk").join("snrsfpprlynixotjipmo");
  s = s.split("https://aixegypt.com/.netlify/functions/sys-push").join("https://jaguarsmart.com/api/sys-push");
  s = s.replace(/\bAIX\b/g, NAME);
  s = s.replace(/\baix\b/g, COMPANY);   // the lower-case word in comments and messages
  return `\n-- #####################################################################################\n-- ## from AIX migration ${name}.sql\n-- #####################################################################################\n` + s.trim() + "\n";
}

const pre = readFileSync(join(here, "parts", "00_before.sql"), "utf8");
const post = readFileSync(join(here, "parts", "99_after.sql"), "utf8");
const body = FILES.map(f => transform(f, readFileSync(join(src, f + ".sql"), "utf8"))).join("");
// The shape of a fresh install (test/run.sh writes it): an older install found on the database is brought to it, see parts/reconcile.sql
const expFile = join(here, "parts", "expected_schema.json");
const expected = existsSync(expFile) ? readFileSync(expFile, "utf8").trim() : "{}";
const rec = readFileSync(join(here, "parts", "reconcile.sql"), "utf8");
const recBefore = `\n-- ---------- 0.5 an older install of the system on this database ----------\ncreate temp table sys__expected on commit drop as select $sysexp$${expected}$sysexp$::jsonb as j;\n`
  + rec.replace("__STRICT__", "false");
const recAfter = "\n-- #####################################################################################\n-- ## the database must now match this version exactly\n-- #####################################################################################\n"
  + rec.replace("__STRICT__", "true").split("\n").filter(l => !l.startsWith("--")).join("\n");
const out = pre.trimEnd() + "\n" + recBefore + body + recAfter + "\n" + post.trimEnd() + "\n";

// Second script: AIX migrations 127 + 128 («جدولي»: the agenda list, the day / week / month calendar, «حوّل لـ»).
// Runs ON TOP of the first script, with the same rewriting (sys_l_* views, company tuya-suez).
const FILES2 = ["127_sys_agenda", "128_sys_schedule"];
const out2 = readFileSync(join(here, "parts", "127_before.sql"), "utf8").trimEnd() + "\n"
  + FILES2.map(f => transform(f, readFileSync(join(src, f + ".sql"), "utf8"))).join("") + "\ncommit;\n";

const left = (out + out2).split("\n").filter(l => /'aix'|aixegypt|netlify\/functions|xenrnhg/i.test(l) && !/^\s*--/.test(l));
if (left.length) { console.error("AIX leftovers in code lines:\n" + left.join("\n")); process.exit(1); }
writeFileSync(join(here, "tuya_suez_system_114_126.sql"), out);
writeFileSync(join(here, "tuya_suez_127_128.sql"), out2);
console.log(`ok: ${out2.split("\n").length} lines -> tuya_suez_127_128.sql`);
console.log(`ok: ${out.split("\n").length} lines -> tuya_suez_system_114_126.sql`);
