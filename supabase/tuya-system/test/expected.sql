-- prints the shape of every sys_* table and function of a FRESH install, as JSON -> parts/expected_schema.json (see test/run.sh)
select jsonb_build_object(
  'functions', (select jsonb_agg(jsonb_build_object('name', p.proname, 'ident', pg_get_function_identity_arguments(p.oid),
                         'res', pg_get_function_result(p.oid), 'nd', p.pronargdefaults) order by p.proname, 2)
                  from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname like 'sys\_%' and p.prokind = 'f'),
  'columns', (select jsonb_agg(jsonb_build_object('t', c.relname, 'c', a.attname, 'type', format_type(a.atttypid, a.atttypmod), 'nn', a.attnotnull,
                       'def', pg_get_expr(d.adbin, d.adrelid), 'idn', a.attidentity::text) order by c.relname, a.attnum)
                from pg_class c join pg_attribute a on a.attrelid = c.oid left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
               where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname like 'sys\_%' and a.attnum > 0 and not a.attisdropped),
  'constraints', (select jsonb_agg(jsonb_build_object('t', c.relname, 'name', con.conname, 'type', con.contype::text, 'def', pg_get_constraintdef(con.oid),
                           'ref', (select rc.relname from pg_class rc where rc.oid = con.confrelid))
                           order by c.relname, case con.contype when 'p' then 0 when 'u' then 1 when 'c' then 2 else 3 end, con.conname)
                    from pg_constraint con join pg_class c on c.oid = con.conrelid
                   where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relname like 'sys\_%'),
  'indexes', (select coalesce(jsonb_agg(jsonb_build_object('t', c.relname, 'name', ic.relname, 'def', pg_get_indexdef(i.indexrelid)) order by ic.relname), '[]')
                from pg_index i join pg_class c on c.oid = i.indrelid join pg_class ic on ic.oid = i.indexrelid
               where c.relnamespace = 'public'::regnamespace and c.relname like 'sys\_%'
                 and not exists (select 1 from pg_constraint con where con.conindid = i.indexrelid)),
  'triggers', (select coalesce(jsonb_agg(jsonb_build_object('t', c.relname, 'name', tg.tgname) order by c.relname, tg.tgname), '[]')
                 from pg_trigger tg join pg_class c on c.oid = tg.tgrelid
                where c.relnamespace = 'public'::regnamespace and c.relname like 'sys\_%' and not tg.tgisinternal));
