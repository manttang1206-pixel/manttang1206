with t as (
 select c.oid, c.relname from pg_class c join pg_namespace n on n.oid=c.relnamespace
 where n.nspname='public' and c.relkind='r'),
tbl as (
 select 1 o, relname k, 'create table if not exists public.'||quote_ident(relname)||' (\n'||
  (select string_agg('  '||quote_ident(a.attname)||' '||format_type(a.atttypid,a.atttypmod)||
     case when a.attnotnull then ' not null' else '' end||
     coalesce(' default '||pg_get_expr(d.adbin,d.adrelid),''), E',\n' order by a.attnum)
   from pg_attribute a left join pg_attrdef d on d.adrelid=a.attrelid and d.adnum=a.attnum
   where a.attrelid=t.oid and a.attnum>0 and not a.attisdropped)||
  coalesce((select E',\n'||string_agg('  constraint '||quote_ident(conname)||' '||pg_get_constraintdef(oid), E',\n' order by contype desc, conname)
   from pg_constraint where conrelid=t.oid and contype in ('p','u','c')),'')||E'\n);' s from t),
fks as (select 2, conrelid::regclass::text, 'alter table '||conrelid::regclass||' add constraint '||quote_ident(conname)||' '||pg_get_constraintdef(oid)||';'
 from pg_constraint where contype='f' and connamespace='public'::regnamespace),
idx as (select 3, tablename, indexdef||';' from pg_indexes where schemaname='public'
 and indexname not in (select conname from pg_constraint where connamespace='public'::regnamespace)),
rls as (select 4, relname, 'alter table public.'||quote_ident(relname)||' enable row level security;' from pg_class where relnamespace='public'::regnamespace and relkind='r' and relrowsecurity),
pol as (select 5, tablename, 'create policy '||quote_ident(policyname)||' on public.'||quote_ident(tablename)||' as '||permissive||' for '||cmd||' to '||array_to_string(roles,', ')||
  coalesce(' using ('||qual||')','')||coalesce(' with check ('||with_check||')','')||';' from pg_policies where schemaname='public'),
vw as (select 6, c.relname, 'create or replace view public.'||quote_ident(c.relname)||' as\n'||pg_get_viewdef(c.oid)
 from pg_class c where relnamespace='public'::regnamespace and relkind='v'),
fn as (select 7, p.proname, pg_get_functiondef(p.oid)||';' from pg_proc p where pronamespace='public'::regnamespace and prokind='f'),
trg as (select 8, tgrelid::regclass::text, pg_get_triggerdef(oid)||';' from pg_trigger where not tgisinternal and tgrelid in (select oid from t)),
gr as (select 9, table_name, 'grant '||string_agg(privilege_type,', ')||' on public.'||quote_ident(table_name)||' to '||grantee||';'
 from information_schema.role_table_grants where table_schema='public' and grantee in ('anon','authenticated') group by table_name, grantee),
cg as (select 10, table_name, 'grant '||privilege_type||' ('||string_agg(quote_ident(column_name),', ' order by column_name)||') on public.'||quote_ident(table_name)||' to '||grantee||';'
 from information_schema.column_privileges where table_schema='public' and grantee in ('anon','authenticated')
 and (table_name,grantee,privilege_type) not in (select table_name,grantee,privilege_type from information_schema.role_table_grants where table_schema='public')
 group by table_name, grantee, privilege_type),
fg as (select 11, p.proname, 'grant execute on function public.'||p.proname||'('||pg_get_function_identity_arguments(p.oid)||') to '||r.rolname||';'
 from pg_proc p cross join pg_roles r where p.pronamespace='public'::regnamespace and r.rolname in ('anon','authenticated') and has_function_privilege(r.oid,p.oid,'execute')),
cr as (select 12, jobname, '-- cron: '||jobname||' ['||schedule||']\n-- '||replace(command,E'\n',E'\n-- ') from cron.job)
select string_agg(s, E'\n\n' order by o,k,s) from (select * from tbl union all select * from fks union all select * from idx union all select * from rls union all select * from pol union all select * from vw union all select * from fn union all select * from trg union all select * from gr union all select * from cg union all select * from fg union all select * from cr) x(o,k,s)
