-- Keep internal DDL/audit trigger functions out of the PostgREST RPC surface.
-- These functions are invoked by PostgreSQL triggers/event triggers only.
-- rls_auto_enable is provided only in environments where the RLS helper
-- event trigger has been installed, so guard it for clean local rebuilds.
do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    execute 'revoke execute on function public.rls_auto_enable() from public, anon, authenticated';
  end if;

  if to_regprocedure('public.trg_audit()') is not null then
    execute 'revoke execute on function public.trg_audit() from public, anon, authenticated';
  end if;

  if to_regprocedure('public.trg_entry_number()') is not null then
    execute 'revoke execute on function public.trg_entry_number() from public, anon, authenticated';
  end if;
end
$$;
