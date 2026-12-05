-- Run as postgres against a disposable seeded database.
begin;
do $$ begin
 if exists(select 1 from pg_tables where schemaname='public' and tablename in ('lodges','profiles','rooms','guests','stays','payments','audit_logs','returns','statutory_rates','inspections','integration_events') and not rowsecurity) then raise exception 'RLS missing'; end if;
 if has_table_privilege('authenticated','public.profiles','UPDATE') or has_table_privilege('authenticated','public.payments','INSERT') then raise exception 'Unsafe write grant'; end if;
 if has_column_privilege('authenticated','public.lodges','owner_name','SELECT') or has_column_privilege('authenticated','public.lodges','phone','SELECT') then raise exception 'Sensitive lodge contact columns are exposed'; end if;
 if has_function_privilege('anon','public.check_out(uuid)','EXECUTE') then raise exception 'Anonymous RPC grant'; end if;
end $$;
set local role authenticated;
do $$ begin
 if exists(select id from public.lodges) then raise exception 'Unaffiliated user can read lodges'; end if;
 begin perform public.check_out(gen_random_uuid()); raise exception 'Unauthorized checkout accepted'; exception when insufficient_privilege then null; end;
end $$;
rollback;
